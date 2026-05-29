# frozen_string_literal: true

module ::DiscourseCommandCenter
  module Commands
    class CreateGroup < DiscourseCommandCenter::Command
      identifier :create_group
      title "command_center.commands.create_group.title"
      description "command_center.commands.create_group.description"
      icon "users"
      triggers "create group", "create new group", "new group", "add group"

      service ::Groups::Create, only: %i[name]
      param :name, :string, required: true

      guardian { |g, _r| g.can_create_group? }

      plan { |r| I18n.t("command_center.plans.create_group", name: r[:name]) }

      # Link the success message to the freshly created group's page.
      result_link do |context:, **|
        group = context[:group]
        { url: "/g/#{group.name}", label: group.name } if group
      end
    end
  end
end
