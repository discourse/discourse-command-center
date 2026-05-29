# frozen_string_literal: true

module ::DiscourseCommandCenter
  # Base class for command-center commands. A command is declared once and from
  # that single declaration we derive the deterministic matcher, the human plan
  # preview, the audited execution, and (later) the LLM tool schema.
  #
  # Subclass it, or wrap an existing Service::Base with the `service` macro:
  #
  #   class DiscourseCommandCenter::Commands::SuspendUser < DiscourseCommandCenter::Command
  #     identifier :suspend_user
  #     title      "command_center.commands.suspend_user.title"
  #     triggers   "suspend", "ban"
  #
  #     service User::Suspend, only: %i[user_id reason suspend_until], map: { user_id: :user }
  #     param :user, :user                              # retype the imported user_id
  #     param :suspend_until, :duration, labels: %w[until for]
  #
  #     guardian { |g, r| g.can_suspend?(r[:user]) }
  #     plan { |r| I18n.t("command_center.plans.suspend_user", user: r[:user].username, until: r[:suspend_until]) }
  #   end
  class Command
    # Maps ActiveModel attribute type symbols (from a service contract) onto the
    # command param types. Overridable per-param with a later `param` call.
    CONTRACT_TYPE_MAP = {
      integer: :integer,
      string: :string,
      boolean: :boolean,
      datetime: :datetime,
      date: :datetime,
      float: :integer,
      decimal: :integer
    }.freeze

    class << self
      def inherited(subclass)
        super
        registered_classes << subclass
      end

      def registered_classes
        @registered_classes ||= []
      end

      # --- DSL --------------------------------------------------------------

      def identifier(value = nil)
        value ? @identifier = value.to_sym : @identifier
      end

      def title(value = nil)
        value ? @title_key = value : @title_key
      end

      def description(value = nil)
        value ? @description_key = value : @description_key
      end

      def icon(value = nil)
        return @icon || "wand-magic-sparkles" if value.nil?
        @icon = value
      end

      def triggers(*words)
        @triggers ||= []
        if words.any?
          @triggers.concat(words.flatten.map { |w| w.to_s.downcase })
        end
        @triggers
      end

      def param(
        name,
        type,
        required: nil,
        labels: [],
        enum: nil,
        maps_to: nil,
        default: nil
      )
        name = name.to_sym
        if (existing = params_defs[name])
          params_defs[name] = existing.merge(
            type: type,
            required: required,
            labels: labels.presence,
            enum: enum,
            maps_to: maps_to,
            default: default
          )
        else
          params_defs[name] = ParamDef.new(
            name: name,
            type: type,
            required: required || false,
            labels: labels,
            enum: enum,
            maps_to: maps_to,
            default: default
          )
        end
      end

      def params_defs
        @params_defs ||= {}
      end

      def ordered_params
        params_defs.values
      end

      def guardian(&block)
        @guardian_block = block if block
        @guardian_block
      end

      def plan(&block)
        @plan_block = block if block
        @plan_block
      end

      # Declares a pre-flight check. The block receives the resolved params and
      # returns a "hit" message (string) to surface in the plan when the
      # condition holds, or a falsy value otherwise. Multiple checks allowed.
      #
      # By default a hit is a non-blocking heads-up (the admin can still
      # confirm). Pass `blocking: true` for conditions that make the command
      # impossible (e.g. already suspended) — these disable Confirm and are
      # enforced server-side at execute, so the action can't run anyway.
      #
      #   check(blocking: true) { |r| I18n.t("...already_suspended") if r[:user]&.suspended? }
      def check(blocking: false, &block)
        checks << { block: block, blocking: blocking } if block
        checks
      end

      def checks
        @checks ||= []
      end

      def execute(&block)
        @execute_block = block if block
        @execute_block
      end

      # Optional hook for service-backed commands: returns the link to surface in
      # the success state ({ url:, label: }) so the result is clickable. Called
      # with the resolved params and the service context (e.g. the created
      # record). execute-block commands build their own `data` instead.
      def result_link(&block)
        @result_link_block = block if block
        @result_link_block
      end

      # Wrap an existing Service::Base: import its contract attributes as params
      # (type, required, enum), and default `execute` to call the service.
      def service(klass, map: {}, only: nil, except: [])
        @service_class = klass
        contract = klass.const_get(:Contract)
        required_attrs = presence_validated_attributes(contract)
        enum_attrs = inclusion_validated_attributes(contract)

        contract.attribute_types.each do |attr_name, attr_type|
          attr = attr_name.to_sym
          next if Array(except).include?(attr)
          next if only && !Array(only).include?(attr)

          param(
            map[attr] || attr,
            CONTRACT_TYPE_MAP.fetch(attr_type.type, :string),
            required: required_attrs.include?(attr),
            enum: enum_attrs[attr],
            maps_to: attr
          )
        end
      end

      attr_reader :service_class

      # --- introspection / invocation --------------------------------------

      def matches_trigger?(token)
        triggers.include?(token.to_s.downcase)
      end

      def guardian_allows?(guardian, resolved)
        return true unless @guardian_block
        !!@guardian_block.call(guardian, resolved)
      end

      # Runs the declared checks against the resolved params and returns the
      # hits as `{ message:, blocking: }`. A misbehaving check never breaks the
      # plan.
      def run_checks(resolved)
        checks.filter_map do |check|
          message =
            begin
              check[:block].call(resolved)
            rescue StandardError
              nil
            end
          { message: message, blocking: check[:blocking] } if message
        end
      end

      def preview(resolved)
        return @plan_block.call(resolved) if @plan_block
        I18n.t(title)
      end

      def run(resolved:, guardian:)
        if @execute_block
          @execute_block.call(resolved: resolved, guardian: guardian)
        elsif @service_class
          run_service(resolved: resolved, guardian: guardian)
        else
          raise "Command #{identifier} defines neither `execute` nor `service`"
        end
      end

      def to_catalog_entry
        {
          id: identifier,
          title: I18n.t(title),
          description: description ? I18n.t(description) : nil,
          icon: icon,
          triggers: triggers,
          params:
            ordered_params.map do |pd|
              { name: pd.name, type: pd.type, required: pd.required? }
            end
        }
      end

      # AI-readiness: the LLM tool schema is derived from the same param defs.
      def to_tool_definition
        {
          name: identifier.to_s,
          description: description ? I18n.t(description) : I18n.t(title),
          parameters: ordered_params.map { |pd| pd.param_type.to_ai_param(pd) }
        }
      end

      private

      def run_service(resolved:, guardian:)
        service_params = {}
        ordered_params.each do |pd|
          next unless resolved.key?(pd.name)
          value = resolved[pd.name]
          value = value.id if value.respond_to?(:id)
          service_params[pd.maps_to] = value
        end

        context =
          @service_class.call(params: service_params, guardian: guardian)
        return Result.from_service_context(context) if context.failure?

        Result.success(
          message: safe_preview(resolved),
          data: result_link_for(resolved, context)
        )
      end

      def result_link_for(resolved, context)
        return {} unless @result_link_block
        @result_link_block.call(resolved: resolved, context: context) || {}
      rescue StandardError
        {}
      end

      def safe_preview(resolved)
        preview(resolved)
      rescue StandardError
        I18n.t(title)
      end

      def presence_validated_attributes(contract)
        contract
          .validators
          .select { |v| v.is_a?(ActiveModel::Validations::PresenceValidator) }
          .flat_map(&:attributes)
          .map(&:to_sym)
      end

      def inclusion_validated_attributes(contract)
        contract
          .validators
          .select { |v| v.is_a?(ActiveModel::Validations::InclusionValidator) }
          .each_with_object({}) do |validator, hash|
            validator.attributes.each do |attr|
              hash[attr.to_sym] = validator.options[:in].to_a
            end
          end
      end
    end
  end
end
