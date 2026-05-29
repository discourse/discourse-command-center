# frozen_string_literal: true

module ::DiscourseCommandCenter
  class CommandsController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    before_action :ensure_logged_in
    before_action :ensure_admin

    # Catalog of commands for the client-side matcher (and the future LLM tool
    # dump). Titles are already translated.
    def catalog
      render json: { commands: Registry.catalog }
    end

    # Builds a plan for a command: every parameter as an editable field (pre-
    # filled with what we detected), a human preview, and whether the actor is
    # allowed once the command is complete. Read-only — nothing is mutated.
    def plan
      command = find_command!
      values, sources, ambiguous = resolve_for_plan(command)
      render json: build_plan(command, values, sources, ambiguous)
    end

    # Re-resolves the submitted params server-side (never trusting the client),
    # re-checks the guardian, runs the command and returns the result/directive.
    def execute
      command = find_command!
      values, errors = coerce_params(command, submitted_params)
      return render_validation_errors(errors) if errors.present?

      missing =
        command.ordered_params.select do |pd|
          pd.required? && !values.key?(pd.name)
        end
      if missing.any?
        return(
          render_validation_errors(missing.map { |pd| missing_message(pd) })
        )
      end

      unless safe_guardian(command, values)
        return(
          render json:
                   failed_json.merge(
                     errors: [I18n.t("command_center.errors.not_allowed")]
                   ),
                 status: :forbidden
        )
      end

      # Blocking checks (e.g. "already suspended") are authoritative — refuse to
      # run, surfacing the hit message rather than letting the action fail deeper.
      blocking = command.run_checks(values).select { |hit| hit[:blocking] }
      if blocking.any?
        return(
          render json:
                   failed_json.merge(
                     errors: blocking.map { |hit| hit[:message] }
                   ),
                 status: :conflict
        )
      end

      result = command.run(resolved: values, guardian: guardian)

      if result.success?
        render json: {
                 success: true,
                 message: result.message,
                 data: result.data,
                 directive: result.directive
               }
      else
        render json: failed_json.merge(errors: result.errors),
               status: result.http_status
      end
    end

    private

    def find_command!
      command = Registry.find(params[:command_id])
      raise Discourse::NotFound unless command
      command
    end

    def submitted_params
      raw = params[:params]
      return {} if raw.blank?
      raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    end

    def resolve_for_plan(command)
      values = {}
      sources = {}
      ambiguous = {}

      if params[:text].present?
        result =
          Parser.parse_for(command, params[:text].to_s, guardian: guardian)
        values = result.values
        sources = result.sources
        ambiguous = result.ambiguous
      end

      if submitted_params.present?
        coerced, = coerce_params(command, submitted_params)
        # Explicit edits (pill/form values) win over parsed values.
        values = values.merge(coerced)
        coerced.each_key { |name| ambiguous.delete(name) }
      end

      [values, sources, ambiguous]
    end

    def coerce_params(command, submitted)
      values = {}
      errors = []

      command.ordered_params.each do |pd|
        scalar = submitted[pd.name.to_s]
        scalar = submitted[pd.name] if scalar.nil?
        next if scalar.nil? || scalar == ""

        result = pd.param_type.coerce(scalar, context_for(pd))
        if result[:error]
          errors << result[:error]
        elsif result.key?(:value)
          values[pd.name] = result[:value]
        end
      end

      [values, errors]
    end

    def build_plan(command, values, sources, ambiguous)
      fields = build_fields(command, values, sources, ambiguous)

      # The guardian can only be judged once everything it needs is filled in.
      # While a required field is empty (or a value is ambiguous) the verdict is
      # "pending" — we surface the form, not a denial. The execute endpoint
      # re-checks the guardian authoritatively once the form is submitted.
      complete =
        ambiguous.empty? &&
          fields.none? { |field| field[:required] && field[:value].blank? }
      allowed = complete ? safe_guardian(command, values) : true

      {
        command_id: command.identifier,
        title: I18n.t(command.title),
        icon: command.icon,
        # Every parameter is an editable field, pre-filled with whatever we
        # detected so the admin can correct a mis-parse before confirming.
        fields: fields,
        preview:
          complete ? safe_preview(command, values) : I18n.t(command.title),
        complete: complete,
        guardian_allowed: allowed,
        blocked: complete && !allowed,
        # Pre-flight hits ({ message:, blocking: }). A blocking hit (e.g.
        # "already suspended") disables Confirm client-side and is enforced at
        # execute.
        hits: command.run_checks(values)
      }
    end

    def build_fields(command, values, sources, ambiguous)
      command.ordered_params.map do |pd|
        param_type = pd.param_type
        candidates = ambiguous[pd.name]
        {
          name: pd.name,
          type: pd.type,
          title: param_title(pd),
          control: param_type.control,
          required: pd.required?,
          value: field_value(pd, values),
          human: (param_type.humanize(values[pd.name]) if values.key?(pd.name)),
          source_token: sources[pd.name],
          options: pd.enum,
          candidates:
            candidates&.map { |candidate| param_type.serialize(candidate) }
        }
      end
    end

    # The value to pre-fill the field's control with — shaped for that control:
    # duration/datetime round-trip through the raw text the admin typed; record
    # choosers get the identifier they expect; everything else its scalar.
    def field_value(pd, values)
      return nil unless values.key?(pd.name)

      value = values[pd.name]
      case pd.type
      when :user
        [value.username]
      when :group, :tag
        value.name
      when :category
        value.id
      else
        # Records aside, this is the chooser/input/calendar-friendly value:
        # duration/datetime serialize to an ISO string the calendar pre-fills.
        pd.param_type.serialize(value)
      end
    end

    def param_title(pd)
      I18n.t("command_center.params.#{pd.name}", default: pd.name.to_s.humanize)
    end

    def missing_message(pd)
      "#{param_title(pd)}: #{I18n.t("errors.messages.blank")}"
    end

    def safe_preview(command, values)
      command.preview(values)
    rescue StandardError
      I18n.t(command.title)
    end

    def safe_guardian(command, values)
      command.guardian_allows?(guardian, values)
    rescue StandardError
      false
    end

    def context_for(pd)
      { guardian: guardian, param_def: pd }
    end

    def render_validation_errors(errors)
      render json: failed_json.merge(errors: Array(errors)),
             status: :unprocessable_entity
    end
  end
end
