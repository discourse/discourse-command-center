# frozen_string_literal: true

module ::DiscourseCommandCenter
  # Param types drive deterministic parsing, the client control used to collect
  # a value, server-side re-resolution at execute time, and the LLM tool schema.
  #
  # Each type has a `kind` that tells the parser how to fill it:
  #   :record  — resolve a token to a DB record (user/category/group/tag)
  #   :pattern — a single token matching a shape (integer/boolean/enum/email/domain)
  #   :stream  — scans the whole remaining token stream for a span (duration/datetime)
  #   :string  — free text, filled last (quoted spans preferred)
  module ParamTypes
    def self.lookup(symbol)
      {
        user: User,
        category: Category,
        group: Group,
        tag: Tag,
        duration: Duration,
        datetime: Timestamp,
        string: FreeText,
        integer: Number,
        boolean: Boolean,
        enum: Enum,
        email: Email,
        domain: Domain
      }[
        symbol.to_sym
      ] || FreeText
    end

    class Base
      def self.kind
        :pattern
      end

      def self.control
        "text"
      end

      # :record — return { value: } / { ambiguous: [records] } / { not_found: token }
      def self.resolve(_value, _context = {})
        { not_found: nil }
      end

      # :pattern — does the token match this type's shape?
      def self.match?(_value, _context = {})
        false
      end

      # :pattern — turn a matched token into its value.
      def self.cast(value, _context = {})
        value
      end

      # :stream — scan raw token strings; return { value:, consumed: [tokens] } or nil.
      def self.scan(_tokens, _context = {})
        nil
      end

      # Re-resolve a client-submitted scalar at execute time (authoritative).
      # Return { value: } or { error: "..." }.
      def self.coerce(scalar, _context = {})
        { value: scalar }
      end

      # JSON-safe representation for the wire (pills + execute payload).
      def self.serialize(value)
        value
      end

      # Human string for the plan preview / pill caption.
      def self.humanize(value)
        value.to_s
      end

      def self.ai_type
        "string"
      end

      def self.to_ai_param(param_def)
        param = {
          name: param_def.name.to_s,
          description:
            I18n.t(
              "command_center.params.#{param_def.name}",
              default: param_def.name.to_s.humanize
            ),
          type: ai_type,
          required: param_def.required?
        }
        param[:enum] = param_def.enum if param_def.enum
        param
      end

      def self.numeric?(value)
        value.is_a?(Integer) || value.to_s.match?(/\A\d+\z/)
      end
    end

    class User < Base
      def self.kind
        :record
      end

      def self.control
        "user"
      end

      def self.resolve(value, context = {})
        value = value.to_s.delete_prefix("@")
        return { not_found: value } if value.blank?

        user = ::User.find_by_username_or_email(value)
        return { value: user } if user

        actor = context[:guardian]&.user
        results =
          UserSearch.new(value, limit: 6, searching_user: actor).search.to_a
        case results.length
        when 0
          { not_found: value }
        when 1
          { value: results.first }
        else
          { ambiguous: results }
        end
      end

      def self.coerce(scalar, _context = {})
        user = (::User.find_by(id: scalar) if numeric?(scalar))
        user ||=
          ::User.find_by_username_or_email(scalar.to_s.delete_prefix("@"))
        if user
          { value: user }
        else
          { error: I18n.t("command_center.errors.execution_failed") }
        end
      end

      def self.serialize(user)
        {
          id: user.id,
          username: user.username,
          name: user.name,
          avatar_template: user.avatar_template
        }
      end

      def self.humanize(user)
        "@#{user.username}"
      end
    end

    class Category < Base
      def self.kind
        :record
      end

      def self.control
        "category"
      end

      def self.resolve(value, _context = {})
        value = value.to_s
        return { not_found: value } if value.blank?

        category =
          ::Category.find_by(slug: value.parameterize) ||
            ::Category.where("lower(name) = ?", value.downcase).first
        return { value: category } if category

        matches = ::Category.where("name ILIKE ?", "%#{value}%").limit(6).to_a
        case matches.length
        when 0
          { not_found: value }
        when 1
          { value: matches.first }
        else
          { ambiguous: matches }
        end
      end

      def self.coerce(scalar, _context = {})
        category = (::Category.find_by(id: scalar) if numeric?(scalar))
        category ||=
          ::Category.where("lower(name) = ?", scalar.to_s.downcase).first
        if category
          { value: category }
        else
          { error: I18n.t("command_center.errors.execution_failed") }
        end
      end

      def self.serialize(category)
        {
          id: category.id,
          name: category.name,
          slug: category.slug,
          color: category.color
        }
      end

      def self.humanize(category)
        category.name
      end
    end

    class Group < Base
      def self.kind
        :record
      end

      def self.control
        "group"
      end

      def self.resolve(value, _context = {})
        value = value.to_s.delete_prefix("@")
        return { not_found: value } if value.blank?

        group = ::Group.find_by(name: value)
        return { value: group } if group

        matches = ::Group.where("name ILIKE ?", "%#{value}%").limit(6).to_a
        case matches.length
        when 0
          { not_found: value }
        when 1
          { value: matches.first }
        else
          { ambiguous: matches }
        end
      end

      def self.coerce(scalar, _context = {})
        group = (::Group.find_by(id: scalar) if numeric?(scalar))
        group ||= ::Group.find_by(name: scalar.to_s)
        if group
          { value: group }
        else
          { error: I18n.t("command_center.errors.execution_failed") }
        end
      end

      def self.serialize(group)
        { id: group.id, name: group.name, full_name: group.full_name }
      end

      def self.humanize(group)
        group.name
      end
    end

    class Tag < Base
      def self.kind
        :record
      end

      def self.control
        "tag"
      end

      def self.resolve(value, _context = {})
        value = value.to_s.delete_prefix("#")
        return { not_found: value } if value.blank?
        tag = ::Tag.where(name: value).first
        tag ? { value: tag } : { not_found: value }
      end

      def self.coerce(scalar, _context = {})
        tag = ::Tag.where(name: scalar.to_s.delete_prefix("#")).first
        if tag
          { value: tag }
        else
          { error: I18n.t("command_center.errors.execution_failed") }
        end
      end

      def self.serialize(tag)
        { id: tag.id, name: tag.name }
      end

      def self.humanize(tag)
        "##{tag.name}"
      end
    end

    class Duration < Base
      UNIT_SECONDS = {
        "min" => 60,
        "minute" => 60,
        "h" => 3600,
        "hr" => 3600,
        "hour" => 3600,
        "d" => 86_400,
        "day" => 86_400,
        "w" => 604_800,
        "wk" => 604_800,
        "week" => 604_800,
        "mo" => 2_592_000,
        "month" => 2_592_000,
        "y" => 31_536_000,
        "yr" => 31_536_000,
        "year" => 31_536_000
      }.freeze

      def self.kind
        :stream
      end

      # Detected from natural language ("3 weeks", "tomorrow", "2d") but edited
      # via a calendar — #coerce accepts both the relative phrase and the ISO
      # date the calendar produces.
      def self.control
        "duration"
      end

      def self.scan(tokens, _context = {})
        lower = tokens.map(&:downcase)

        if (index = lower.index("forever"))
          return { value: 1000.years.from_now, consumed: [tokens[index]] }
        end
        if (index = lower.index("tomorrow"))
          return { value: 1.day.from_now, consumed: [tokens[index]] }
        end

        # Compact single token, e.g. "3w" / "2d" / "30min".
        lower.each_with_index do |token, position|
          if (match = token.match(/\A(\d+)(min|mo|wk|hr|yr|[hdwy])\z/))
            seconds = seconds_for(match[1].to_i, match[2])
            if seconds
              return(
                {
                  value: seconds.seconds.from_now,
                  consumed: [tokens[position]]
                }
              )
            end
          end
        end

        # Two adjacent tokens, e.g. "3 weeks".
        lower
          .each_cons(2)
          .with_index do |(num, unit), position|
            next unless num.match?(/\A\d+\z/)
            seconds = seconds_for(num.to_i, unit)
            if seconds
              return(
                {
                  value: seconds.seconds.from_now,
                  consumed: [tokens[position], tokens[position + 1]]
                }
              )
            end
          end

        nil
      end

      def self.seconds_for(amount, unit)
        unit = unit.to_s.downcase
        per = UNIT_SECONDS[unit] || UNIT_SECONDS[unit.sub(/s\z/, "")]
        per && amount * per
      end

      def self.coerce(scalar, context = {})
        return { value: scalar } if scalar.is_a?(::Time)

        text = scalar.to_s.strip
        # Relative phrases first ("3 weeks", "tomorrow", "2d") ...
        match = scan(text.split(/\s+/), context)
        return { value: match[:value] } if match

        # ... then an absolute timestamp.
        time = Time.zone.parse(text)
        return { value: time } if time
        { error: I18n.t("command_center.errors.execution_failed") }
      rescue ArgumentError
        { error: I18n.t("command_center.errors.execution_failed") }
      end

      def self.serialize(time)
        time.iso8601
      end

      def self.humanize(time)
        time.strftime("%b %-d, %Y")
      end
    end

    class Timestamp < Base
      def self.kind
        :stream
      end

      def self.control
        "date"
      end

      def self.scan(tokens, context = {})
        tokens.each_with_index do |token, index|
          next unless token.match?(/\A\d{4}-\d{2}-\d{2}/)
          begin
            return { value: Time.zone.parse(token), consumed: [token] }
          rescue ArgumentError
            next
          end
        end
        Duration.scan(tokens, context)
      end

      def self.coerce(scalar, context = {})
        Duration.coerce(scalar, context)
      end

      def self.serialize(time)
        time.iso8601
      end

      def self.humanize(time)
        time.strftime("%b %-d, %Y")
      end
    end

    class FreeText < Base
      def self.kind
        :string
      end

      def self.control
        "text"
      end

      def self.coerce(scalar, _context = {})
        { value: scalar.to_s }
      end
    end

    class Number < Base
      def self.control
        "number"
      end

      def self.match?(value, _context = {})
        value.to_s.match?(/\A-?\d+\z/)
      end

      def self.cast(value, _context = {})
        value.to_i
      end

      def self.coerce(scalar, _context = {})
        { value: scalar.to_i }
      end

      def self.ai_type
        "integer"
      end
    end

    class Boolean < Base
      TRUTHY = %w[true yes on enable enabled].freeze
      FALSEY = %w[false no off disable disabled].freeze

      def self.control
        "toggle"
      end

      def self.match?(value, _context = {})
        (TRUTHY + FALSEY).include?(value.to_s.downcase)
      end

      def self.cast(value, _context = {})
        TRUTHY.include?(value.to_s.downcase)
      end

      def self.coerce(scalar, _context = {})
        { value: ActiveModel::Type::Boolean.new.cast(scalar) }
      end

      def self.ai_type
        "boolean"
      end
    end

    class Enum < Base
      def self.control
        "select"
      end

      def self.match?(value, context = {})
        allowed = context[:param_def]&.enum
        allowed.present? && allowed.map(&:to_s).include?(value.to_s)
      end

      def self.cast(value, _context = {})
        value.to_s
      end

      def self.coerce(scalar, _context = {})
        { value: scalar.to_s }
      end
    end

    class Email < Base
      def self.match?(value, _context = {})
        value.to_s.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
      end

      def self.coerce(scalar, _context = {})
        { value: scalar.to_s }
      end
    end

    class Domain < Base
      def self.match?(value, _context = {})
        value = value.to_s.delete_prefix("@")
        value.match?(/\A[a-z0-9.-]+\.[a-z]{2,}\z/i)
      end

      def self.cast(value, _context = {})
        value.to_s.delete_prefix("@").downcase
      end

      def self.coerce(scalar, _context = {})
        { value: scalar.to_s.delete_prefix("@").downcase }
      end
    end
  end
end
