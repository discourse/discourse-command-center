# frozen_string_literal: true

module ::DiscourseCommandCenter
  module Commands
    # Impersonation mutates the session, so the server can't "apply" it from the
    # JSON endpoint. We hand the client a directive to POST the existing
    # /admin/impersonate endpoint (which sets the session + audits) and then
    # reload as the impersonated user.
    class Impersonate < DiscourseCommandCenter::Command
      identifier :impersonate
      title "command_center.commands.impersonate.title"
      description "command_center.commands.impersonate.description"
      icon "user-secret"
      triggers "impersonate"

      param :user, :user, required: true

      guardian { |g, r| g.can_impersonate?(r[:user]) }

      plan do |r|
        I18n.t(
          "command_center.plans.impersonate",
          user: r[:user]&.username || "?"
        )
      end

      execute do |resolved:, guardian:|
        user = resolved[:user]
        DiscourseCommandCenter::Result.success(
          message:
            I18n.t("command_center.plans.impersonate", user: user.username),
          directive: {
            type: "ajax_then_redirect",
            method: "POST",
            url: "/admin/impersonate",
            data: {
              username_or_email: user.username
            },
            redirect: "/"
          }
        )
      end
    end
  end
end
