# frozen_string_literal: true

module ::DiscourseCommandCenter
  module Commands
    class SilenceUser < DiscourseCommandCenter::Command
      identifier :silence_user
      title "command_center.commands.silence_user.title"
      description "command_center.commands.silence_user.description"
      icon "comment-slash"
      triggers "silence", "mute"

      service ::User::Silence,
              only: %i[user_id reason silenced_till],
              map: {
                user_id: :user
              }
      param :user, :user
      param :silenced_till, :duration, labels: %w[until for]
      param :reason, :string, labels: %w[reason because]

      guardian { |g, r| g.can_silence_user?(r[:user]) }

      # Block if the target is already silenced.
      check(blocking: true) do |r|
        user = r[:user]
        if user&.silenced?
          I18n.t(
            "command_center.checks.silence_user.already_silenced",
            user: user.username,
            until: user.silenced_till&.strftime("%b %-d, %Y")
          )
        end
      end

      plan do |r|
        I18n.t(
          "command_center.plans.silence_user",
          user: r[:user]&.username || "?",
          until:
            r[:silenced_till] ? r[:silenced_till].strftime("%b %-d, %Y") : "…"
        )
      end

      # Link the success message to the silenced user's admin page.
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
