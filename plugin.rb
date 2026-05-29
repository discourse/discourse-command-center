# frozen_string_literal: true

# name: discourse-command-center
# about: Type-away admin command palette — maps plain-language commands onto Discourse admin actions, with plan-mode confirmation.
# version: 0.1
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-command-center

enabled_site_setting :command_center_enabled

register_asset "stylesheets/command-center.scss"

# Admin reference page listing every available command (Admin → Plugins →
# Command center). The JSON API engine lives at /admin/command-center so this
# /admin/plugins/discourse-command-center page can render without colliding.
add_admin_route "command_center.title",
                "discourse-command-center",
                use_new_show_route: true

register_svg_icon "ban"
register_svg_icon "circle-info"
register_svg_icon "pencil"
register_svg_icon "comment-slash"
register_svg_icon "folder-plus"
register_svg_icon "shield-halved"
register_svg_icon "user-secret"
register_svg_icon "users"
register_svg_icon "wand-magic-sparkles"

module ::DiscourseCommandCenter
  PLUGIN_NAME = "discourse-command-center"
end

require_relative "lib/discourse_command_center/engine"

# Lets other plugins contribute commands: `DiscoursePluginRegistry.command_center_commands << MyCommand`.
# Auto-filtered when the contributing plugin is disabled.
DiscoursePluginRegistry.define_filtered_register(:command_center_commands)

after_initialize do
  # Command classes self-register via Command.inherited, but only once loaded.
  # Reference each built-in command constant so the autoloader loads (and
  # registers) it. Auto-discovers any new file dropped into commands/.
  Dir[
    File.expand_path("lib/discourse_command_center/commands/*.rb", __dir__)
  ].each do |file|
    "DiscourseCommandCenter::Commands::#{File.basename(file, ".rb").camelize}".constantize
  end
end
