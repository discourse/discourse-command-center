# frozen_string_literal: true

module ::DiscourseCommandCenter
  module Commands
    # Granting admin is gated behind 2FA / email confirmation, so it cannot be
    # completed in a single request. Instead of mutating state, we route the
    # admin to the user's admin page where the existing (audited, 2FA-gated)
    # flow lives.
    class GrantAdmin < DiscourseCommandCenter::Command
      identifier :grant_admin
      title "command_center.commands.grant_admin.title"
      description "command_center.commands.grant_admin.description"
      icon "shield-halved"
      triggers "grant admin", "make admin"

      param :user, :user, required: true

      guardian { |g, r| g.can_grant_admin?(r[:user]) }

      plan do |r|
        I18n.t(
          "command_center.plans.grant_admin",
          user: r[:user]&.username || "?"
        )
      end

      execute do |resolved:, guardian:|
        user = resolved[:user]
        DiscourseCommandCenter::Result.success(
          message:
            I18n.t("command_center.plans.grant_admin", user: user.username),
          directive: {
            type: "route",
            url: "/admin/users/#{user.id}/#{user.username}"
          }
        )
      end
    end
  end
end
