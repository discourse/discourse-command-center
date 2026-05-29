import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { matchCommands } from "discourse/plugins/discourse-command-center/discourse/lib/command-catalog";

const CATALOG = [
  {
    id: "suspend_user",
    title: "Suspend a user",
    description: "Suspend a user.",
    icon: "ban",
    triggers: ["suspend", "ban"],
  },
  {
    id: "create_category",
    title: "Create a category",
    description: "Create a category.",
    icon: "folder-plus",
    triggers: ["create category", "new category"],
  },
];

module("Unit | command-center | matchCommands", function (hooks) {
  setupTest(hooks);

  test("matches a trigger prefix while still typing", function (assert) {
    const rows = matchCommands("susp", CATALOG);
    assert.deepEqual(
      rows.map((row) => row.id),
      ["suspend_user"]
    );
  });

  test("matches an alias and flags that arguments were detected", function (assert) {
    const rows = matchCommands("ban someone", CATALOG);
    assert.strictEqual(rows.length, 1);
    assert.strictEqual(rows[0].id, "suspend_user");
    // The description switches to the "details detected" hint once args follow.
    assert.notStrictEqual(rows[0].description, "Suspend a user.");
  });

  test("matches multi-word triggers", function (assert) {
    assert.deepEqual(
      matchCommands("create category 'radios'", CATALOG).map((row) => row.id),
      ["create_category"]
    );
  });

  test("returns nothing for a query shorter than two characters", function (assert) {
    assert.deepEqual(matchCommands("s", CATALOG), []);
  });

  test("returns nothing when no trigger matches", function (assert) {
    assert.deepEqual(matchCommands("hello there", CATALOG), []);
  });
});
