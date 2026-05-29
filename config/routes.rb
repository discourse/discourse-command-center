# frozen_string_literal: true

DiscourseCommandCenter::Engine.routes.draw do
  scope "/", defaults: { format: :json } do
    get "catalog" => "commands#catalog"
    post "plan" => "commands#plan"
    post "execute" => "commands#execute"
  end
end

Discourse::Application.routes.draw do
  # Mounted off /admin/plugins/* so the admin config page can own
  # /admin/plugins/command-center without colliding with this JSON API.
  mount ::DiscourseCommandCenter::Engine, at: "/admin/command-center"

  # Make the admin "Commands" page deep-linkable. Core only defines
  # /admin/plugins/:plugin_id and .../settings, so a hard GET to our sub-route
  # 404s. Route it to the same controller as core's plugin show page: for an
  # HTML request `check_xhr` renders the admin SPA, which then client-routes to
  # the commandList page.
  get "/admin/plugins/discourse-command-center/commands" => "admin/plugins#show",
      :constraints => StaffConstraint.new,
      :defaults => {
        plugin_id: "discourse-command-center",
      }
end
