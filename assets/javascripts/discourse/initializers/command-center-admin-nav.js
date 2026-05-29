import { withPluginApi } from "discourse/lib/plugin-api";

const PLUGIN_ID = "discourse-command-center";

// Adds the "Commands" reference tab under Admin → Plugins → Command center.
export default {
  name: "command-center-admin-nav",

  initialize(container) {
    const currentUser = container.lookup("service:current-user");
    if (!currentUser?.admin) {
      return;
    }

    withPluginApi((api) => {
      api.setAdminPluginIcon(PLUGIN_ID, "wand-magic-sparkles");
      api.addAdminPluginConfigurationNav(PLUGIN_ID, [
        {
          label: "command_center.admin.commands_nav",
          route: "adminPlugins.show.commandList",
        },
      ]);
    });
  },
};
