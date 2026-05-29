# frozen_string_literal: true

module ::DiscourseCommandCenter
  # Outcome of running a command. `directive` lets a command hand a follow-up
  # action back to the client instead of mutating state on the server (used for
  # session-changing or multi-step flows like impersonate / grant admin).
  class Result
    STATUSES = {
      ok: 200,
      bad_request: 400,
      forbidden: 403,
      not_found: 404,
      conflict: 409,
      unprocessable_entity: 422
    }.freeze

    attr_reader :data, :errors, :status, :directive, :message

    def initialize(
      success:,
      data: {},
      errors: [],
      status: :ok,
      directive: nil,
      message: nil
    )
      @success = success
      @data = data
      @errors = Array(errors)
      @status = status
      @directive = directive
      @message = message
    end

    def success?
      @success
    end

    def http_status
      STATUSES.fetch(status, 200)
    end

    def self.success(data: {}, directive: nil, message: nil)
      new(success: true, data:, directive:, message:, status: :ok)
    end

    def self.error(errors, status: :unprocessable_entity)
      new(success: false, errors:, status:)
    end

    # Builds a failure result from a failed Service::Base context, surfacing
    # contract validation messages where available.
    def self.from_service_context(context)
      contract = context[:params]
      if contract.respond_to?(:errors) && contract.errors.present?
        error(contract.errors.full_messages, status: :unprocessable_entity)
      else
        error(
          [I18n.t("command_center.errors.execution_failed")],
          status: :unprocessable_entity
        )
      end
    end
  end
end
