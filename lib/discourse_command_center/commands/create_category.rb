# frozen_string_literal: true

module ::DiscourseCommandCenter
  module Commands
    class CreateCategory < DiscourseCommandCenter::Command
      identifier :create_category
      title "command_center.commands.create_category.title"
      description "command_center.commands.create_category.description"
      icon "folder-plus"
      triggers "create category",
               "create new category",
               "new category",
               "add category"

      param :name, :string, required: true

      guardian { |g, _r| g.can_create?(::Category) }

      plan do |r|
        I18n.t("command_center.plans.create_category", name: r[:name])
      end

      execute do |resolved:, guardian:|
        category = ::Category.new(name: resolved[:name], user: guardian.user)

        if category.save
          ::StaffActionLogger.new(guardian.user).log_category_creation(category)
          DiscourseCommandCenter::Result.success(
            message:
              I18n.t(
                "command_center.plans.create_category",
                name: category.name
              ),
            data: {
              category_id: category.id,
              url: "/c/#{category.slug}/#{category.id}",
              label: category.name
            }
          )
        else
          DiscourseCommandCenter::Result.error(category.errors.full_messages)
        end
      end
    end
  end
end
