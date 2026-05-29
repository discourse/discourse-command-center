import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

// Memoised load of the command catalog so we only hit the server once per
// session. Resolves to the array of command descriptors.
let loadPromise = null;

export function loadCommandCatalog() {
  loadPromise ||= ajax("/admin/command-center/catalog.json")
    .then((result) => result.commands || [])
    .catch(() => []);
  return loadPromise;
}

// For tests.
export function resetCommandCatalog() {
  loadPromise = null;
}

// Pure matcher: given the catalog, return command rows for the current filter.
// A command matches when the query starts with one of its triggers
// ("ban arianna" -> Suspend, with args) or the query is a prefix of a trigger
// ("susp" -> Suspend, still typing).
export function matchCommands(filter, commands) {
  const query = (filter || "").trim().toLowerCase();
  if (query.length < 2) {
    return [];
  }

  const rows = [];
  for (const command of commands) {
    let matched = false;
    let hasArgs = false;

    for (const trigger of command.triggers) {
      if (query === trigger || query.startsWith(`${trigger} `)) {
        matched = true;
        hasArgs = query.length > trigger.length;
        break;
      }
      if (trigger.startsWith(query)) {
        matched = true;
        break;
      }
    }

    if (matched) {
      rows.push({
        id: command.id,
        label: command.title,
        description: hasArgs
          ? i18n("command_center.params_detected")
          : command.description,
        icon: command.icon,
      });
    }
  }

  return rows;
}
