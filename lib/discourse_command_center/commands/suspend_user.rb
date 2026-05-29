# frozen_string_literal: true

module ::DiscourseCommandCenter
  module Commands
    class SuspendUser < DiscourseCommandCenter::Command
      identifier :suspend_user
      title "command_center.commands.suspend_user.title"
      description "command_center.commands.suspend_user.description"
      icon "ban"
      triggers "suspend", "ban"

      # Wrap the existing service: imports reason (required) + suspend_until.
      service ::User::Suspend,
              only: %i[user_id reason suspend_until],
              map: {
                user_id: :user
              }
      param :user, :user
      param :suspend_until, :duration, labels: %w[until for]
      param :reason, :string, labels: %w[reason because]

      guardian { |g, r| g.can_suspend?(r[:user]) }

      # Block if the target is already suspended (the service would reject it at
      # execute time anyway).
      check(blocking: true) do |r|
        user = r[:user]
        if user&.suspended?
          I18n.t(
            "command_center.checks.suspend_user.already_suspended",
            user: user.username,
            until: user.suspended_till&.strftime("%b %-d, %Y")
          )
        end
      end

      plan do |r|
        I18n.t(
          "command_center.plans.suspend_user",
          user: r[:user]&.username || "?",
          until:
            r[:suspend_until] ? r[:suspend_until].strftime("%b %-d, %Y") : "…"
        )
      end

      # Link the success message to the suspended user's admin page.
      result_link do |resolved:, **|
        user = resolved[:user]
        if user
          {
            url: "/admin/users/#{user.id}/#{user.username}",
            label: "@#{user.username}"
          }
        end
      end
    end
  end
end
