# frozen_string_literal: true

module ::DiscourseCommandCenter
  # Turns a raw command string into a structured parse: which command, which
  # parameters were resolved (and from which source token), which are ambiguous,
  # and what's left over. Fully deterministic — no LLM.
  #
  # Slot filling runs in passes designed to avoid greedy mis-parsing:
  #   1. labeled    — "until 3 weeks", "reason spam"
  #   2. stream     — duration/datetime spans, claimed anywhere in the input
  #   3. positional — records (user/category/group) and patterns, skipping
  #                   stopwords so "grant admin to alice" doesn't bind "to"
  #   4. strings    — quoted spans first, then remaining free text, filled last
  module Parser
    Token = Struct.new(:value, :quoted)

    ParseResult =
      Struct.new(
        :command,
        :values,
        :sources,
        :ambiguous,
        :not_found,
        :leftover,
        keyword_init: true
      )

    STOPWORDS = %w[
      to
      the
      a
      an
      for
      of
      with
      on
      in
      into
      as
      and
      from
      by
      user
      group
      category
    ].freeze

    def self.parse(text, guardian:)
      tokens = tokenize(text)
      command, rest = match_command(tokens)
      return nil unless command
      fill(command, rest, guardian: guardian)
    end

    # Parse parameters for a known command (the client already matched the
    # trigger). Strips that command's longest matching trigger prefix, then
    # fills the remaining tokens.
    def self.parse_for(command, text, guardian:)
      tokens = tokenize(text)
      fill(command, strip_trigger(command, tokens), guardian: guardian)
    end

    def self.strip_trigger(command, tokens)
      bare = tokens.map { |t| t.value.downcase }
      best_length = 0
      command.triggers.each do |trigger|
        words = trigger.split(/\s+/)
        next if words.length > tokens.length
        next unless bare[0, words.length] == words
        best_length = words.length if words.length > best_length
      end

      # No complete trigger word matched, but the client matched this command —
      # which means the input is still a prefix of one of its triggers ("suspe"
      # for "suspend"). The leading tokens are the command name being typed, not
      # arguments, so drop them all rather than binding "suspe" to a string param.
      if best_length.zero? && partial_trigger?(command, bare.join(" "))
        return []
      end

      tokens[best_length..] || []
    end

    # True when the text is a non-empty strict prefix of one of the command's
    # triggers (i.e. the user hasn't finished typing the trigger yet).
    def self.partial_trigger?(command, query)
      return false if query.empty?
      command.triggers.any? do |trigger|
        trigger != query && trigger.start_with?(query)
      end
    end

    def self.tokenize(text)
      tokens = []
      text
        .to_s
        .scan(/'([^']*)'|"([^"]*)"|(\S+)/) do |single, double, bare|
          if single || double
            tokens << Token.new(single || double, true)
          else
            tokens << Token.new(bare, false)
          end
        end
      tokens
    end

    # Longest-prefix trigger match against the leading bare tokens.
    def self.match_command(tokens)
      bare = tokens.map { |t| t.value.downcase }
      best = nil # [command, word_count]

      Registry.all.each do |command|
        command.triggers.each do |trigger|
          words = trigger.split(/\s+/)
          next if words.length > tokens.length
          next unless bare[0, words.length] == words
          best = [command, words.length] if best.nil? || words.length > best[1]
        end
      end

      return nil, tokens unless best
      [best[0], tokens[best[1]..] || []]
    end

    def self.fill(command, tokens, guardian:)
      remaining = tokens.dup
      values = {}
      sources = {}
      ambiguous = {}
      not_found = {}
      defs = command.ordered_params

      fill_labeled(defs, remaining, guardian, values, sources, ambiguous)
      fill_streams(defs, remaining, guardian, values, sources)
      fill_positional(defs, remaining, guardian, values, sources, ambiguous)
      fill_strings(defs, remaining, values, sources)

      ParseResult.new(
        command: command,
        values: values,
        sources: sources,
        ambiguous: ambiguous,
        not_found: not_found,
        leftover: remaining.map(&:value)
      )
    end

    def self.fill_labeled(defs, remaining, guardian, values, sources, ambiguous)
      defs.each do |pd|
        if pd.labels.empty? || values.key?(pd.name) || ambiguous.key?(pd.name)
          next
        end
        label_index =
          remaining.find_index do |t|
            !t.quoted && pd.labels.include?(t.value.downcase)
          end
        next unless label_index

        param_type = pd.param_type
        if param_type.kind == :stream
          after =
            (remaining[(label_index + 1)..] || []).reject(&:quoted).map(&:value)
          match = param_type.scan(after, context_for(pd, guardian))
          next unless match
          set_value(
            values,
            sources,
            pd,
            match[:value],
            match[:consumed].join(" ")
          )
          consume_token!(remaining, remaining[label_index])
          match[:consumed].each { |value| consume_value!(remaining, value) }
        else
          candidate = remaining[label_index + 1]
          next unless candidate
          claimed =
            claim_token(
              pd,
              candidate.value,
              guardian,
              values,
              sources,
              ambiguous
            )
          consume_token!(remaining, remaining[label_index])
          consume_token!(remaining, candidate) if claimed
        end
      end
    end

    def self.fill_streams(defs, remaining, guardian, values, sources)
      defs.each do |pd|
        next unless pd.param_type.kind == :stream
        next if values.key?(pd.name)
        match =
          pd.param_type.scan(
            remaining.reject(&:quoted).map(&:value),
            context_for(pd, guardian)
          )
        next unless match
        set_value(
          values,
          sources,
          pd,
          match[:value],
          match[:consumed].join(" ")
        )
        match[:consumed].each { |value| consume_value!(remaining, value) }
      end
    end

    def self.fill_positional(
      defs,
      remaining,
      guardian,
      values,
      sources,
      ambiguous
    )
      defs.each do |pd|
        kind = pd.param_type.kind
        next if %i[record pattern].exclude?(kind)
        next if values.key?(pd.name) || ambiguous.key?(pd.name)

        claimed = nil
        remaining.each do |token|
          next if token.quoted || STOPWORDS.include?(token.value.downcase)
          if try_claim(pd, token.value, guardian, values, sources, ambiguous)
            claimed = token
            break
          end
        end
        consume_token!(remaining, claimed) if claimed
      end
    end

    def self.fill_strings(defs, remaining, values, sources)
      string_defs =
        defs.select do |pd|
          pd.param_type.kind == :string && !values.key?(pd.name)
        end
      return if string_defs.empty?

      string_defs.each_with_index do |pd, index|
        quoted = remaining.find(&:quoted)
        if quoted
          set_value(values, sources, pd, quoted.value, quoted.value)
          consume_token!(remaining, quoted)
        elsif index == string_defs.length - 1
          free = remaining.reject(&:quoted)
          next if free.empty?
          text = free.map(&:value).join(" ")
          set_value(values, sources, pd, text, text)
          free.each { |token| consume_token!(remaining, token) }
        else
          free = remaining.reject(&:quoted).first
          next unless free
          set_value(values, sources, pd, free.value, free.value)
          consume_token!(remaining, free)
        end
      end
    end

    # Tries to claim a token without forcing — used in the positional pass.
    # Returns true if the token was consumed (resolved or ambiguous).
    def self.try_claim(pd, token_value, guardian, values, sources, ambiguous)
      param_type = pd.param_type
      case param_type.kind
      when :record
        result = param_type.resolve(token_value, context_for(pd, guardian))
        if result[:value]
          set_value(values, sources, pd, result[:value], token_value)
          true
        elsif result[:ambiguous]
          ambiguous[pd.name] = result[:ambiguous]
          sources[pd.name] = token_value
          true
        else
          false
        end
      when :pattern
        if param_type.match?(token_value, context_for(pd, guardian))
          set_value(
            values,
            sources,
            pd,
            param_type.cast(token_value, context_for(pd, guardian)),
            token_value
          )
          true
        else
          false
        end
      else
        false
      end
    end

    # Forces a labeled token onto a param (the user explicitly labeled it).
    def self.claim_token(pd, token_value, guardian, values, sources, ambiguous)
      param_type = pd.param_type
      case param_type.kind
      when :record
        result = param_type.resolve(token_value, context_for(pd, guardian))
        if result[:value]
          set_value(values, sources, pd, result[:value], token_value)
          true
        elsif result[:ambiguous]
          ambiguous[pd.name] = result[:ambiguous]
          sources[pd.name] = token_value
          true
        else
          false
        end
      else
        cast =
          (
            if param_type.respond_to?(:cast)
              param_type.cast(token_value, context_for(pd, guardian))
            else
              token_value
            end
          )
        set_value(values, sources, pd, cast, token_value)
        true
      end
    end

    def self.set_value(values, sources, pd, value, source)
      values[pd.name] = value
      sources[pd.name] = source
    end

    def self.consume_token!(remaining, token)
      return unless token
      index = remaining.index(token)
      remaining.delete_at(index) if index
    end

    def self.consume_value!(remaining, value)
      index = remaining.find_index { |t| !t.quoted && t.value == value }
      remaining.delete_at(index) if index
    end

    def self.context_for(pd, guardian)
      { guardian: guardian, param_def: pd }
    end
  end
end
