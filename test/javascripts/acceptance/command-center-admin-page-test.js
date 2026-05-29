import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Command center | admin commands page", function (needs) {
  needs.user({ admin: true });
  needs.settings({ command_center_enabled: true });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-command-center.json", () =>
      helper.response({
        id: "discourse-command-center",
        name: "discourse-command-center",
        enabled: true,
        has_settings: true,
        humanized_name: "Command center",
        admin_route: {
          label: "command_center.title",
          location: "discourse-command-center",
          use_new_show_route: true,
        },
      })
    );

    server.get("/admin/command-center/catalog.json", () =>
      helper.response({
        commands: [
          {
            id: "suspend_user",
            title: "Suspend a user",
            description: "Suspend a user.",
            icon: "ban",
            triggers: ["suspend", "ban"],
            params: [{ name: "user", type: "user", required: true }],
          },
        ],
      })
    );
  });

  test("the route resolves and lists the commands", async function (assert) {
    await visit("/admin/plugins/discourse-command-center/commands");

    assert
      .dom(".command-center-admin__item")
      .exists("renders a row per command");
    assert
      .dom(".command-center-admin")
      .containsText("Suspend a user", "shows the command title");
    assert
      .dom(".command-center-admin__chip")
      .exists("shows the triggers/params chips");
  });
});
