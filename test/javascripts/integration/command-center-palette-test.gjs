import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminSearch from "discourse/admin/components/admin-search";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import CommandCenterDashboard from "discourse/plugins/discourse-command-center/discourse/connectors/admin-dashboard-top/command-center";
import CommandCenterPalette from "discourse/plugins/discourse-command-center/discourse/connectors/admin-search-palette/command-center";
import { resetCommandCatalog } from "discourse/plugins/discourse-command-center/discourse/lib/command-catalog";

const CATALOG = {
  commands: [
    {
      id: "suspend_user",
      title: "Suspend a user",
      description: "Suspend a user.",
      icon: "ban",
      triggers: ["suspend", "ban"],
    },
  ],
};

module("Integration | Connector | command-center palette", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    logIn(this.owner);
    updateCurrentUser({ admin: true });
    this.siteSettings.command_center_enabled = true;
    resetCommandCatalog();
    pretender.get("/admin/command-center/catalog.json", () =>
      response(CATALOG)
    );
  });

  test("shows the matching command for a trigger", async function (assert) {
    const outletArgs = { filter: "ban", closeModal: () => {} };

    await render(
      <template><CommandCenterPalette @outletArgs={{outletArgs}} /></template>
    );

    assert
      .dom(
        ".command-center__group[data-group='commands'] .command-center__result"
      )
      .exists("renders the command row")
      .hasText(/Suspend a user/);
  });

  test("browses all commands before anything is typed", async function (assert) {
    const outletArgs = { filter: "", closeModal: () => {} };

    await render(
      <template><CommandCenterPalette @outletArgs={{outletArgs}} /></template>
    );

    assert
      .dom(
        ".command-center__group[data-group='commands'] .command-center__result"
      )
      .exists({ count: 1 }, "lists every command as a browse list")
      .hasText(/Suspend a user/);
    assert
      .dom(".command-center__intro")
      .exists("shows the intro so search-anything is discoverable");
  });

  test("labels the core results with a Search results header when present", async function (assert) {
    const outletArgs = { filter: "ban", hasResults: 3, closeModal: () => {} };

    await render(
      <template><CommandCenterPalette @outletArgs={{outletArgs}} /></template>
    );

    assert
      .dom(".command-center__search-results-header")
      .exists("shows the search results header when core has results")
      .hasText(/Search results/);
  });

  test("hides the Search results header when core has no results", async function (assert) {
    const outletArgs = { filter: "ban", hasResults: 0, closeModal: () => {} };

    await render(
      <template><CommandCenterPalette @outletArgs={{outletArgs}} /></template>
    );

    assert.dom(".command-center__search-results-header").doesNotExist();
  });

  test("renders inline on the dashboard with a titled search bar", async function (assert) {
    await render(<template><CommandCenterDashboard /></template>);

    assert
      .dom(".command-center-dashboard")
      .exists("renders the dashboard card");
    assert
      .dom(".command-center-dashboard .admin-search__input-field")
      .exists("includes the command center search input");
  });

  test("stays collapsed on the dashboard until the admin types", async function (assert) {
    const outletArgs = {
      filter: "",
      context: "dashboard",
      closeModal: () => {},
    };

    await render(
      <template><CommandCenterPalette @outletArgs={{outletArgs}} /></template>
    );

    assert
      .dom(".command-center__group[data-group='commands']")
      .doesNotExist("no browse list before typing on the dashboard");
    assert
      .dom(".command-center__intro")
      .doesNotExist("no intro block on the dashboard (the card has its own)");
  });

  test("renders nothing when the setting is disabled", async function (assert) {
    this.siteSettings.command_center_enabled = false;
    const outletArgs = { filter: "ban", closeModal: () => {} };

    await render(
      <template><CommandCenterPalette @outletArgs={{outletArgs}} /></template>
    );

    assert.dom(".command-center").doesNotExist();
  });

  // The real path: the command center reaches the palette through the
  // `admin-search-palette` plugin outlet inside core's admin search.
  test("surfaces the command through the admin-search outlet as you type", async function (assert) {
    await render(<template><AdminSearch /></template>);
    await fillIn(".admin-search__input-field", "ban");

    assert
      .dom(
        ".command-center__group[data-group='commands'] .command-center__result"
      )
      .exists("the plugin outlet renders the command center palette");
  });
});
