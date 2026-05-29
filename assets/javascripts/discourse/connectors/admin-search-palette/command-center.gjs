import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import getURL from "discourse/lib/get-url";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import AdminCommandPlanCard from "../../components/admin-command-plan-card";
import { loadCommandCatalog, matchCommands } from "../../lib/command-catalog";

const PLAN_ACTIVE_CLASS = "command-center--plan-active";

// The whole command center UI lives here. Core only provides the
// `admin-search-palette` outlet (current filter + closeModal); everything below
// — matching commands, user quick actions, and plan mode — is plugin-owned.
export default class CommandCenterPalette extends Component {
  @service siteSettings;
  @service currentUser;

  @tracked catalog = [];
  @tracked userResults = [];
  @tracked activeCommand = null;

  constructor() {
    super(...arguments);
    if (this.enabled) {
      loadCommandCatalog().then((catalog) => (this.catalog = catalog));
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    document.body.classList.remove(PLAN_ACTIVE_CLASS);
  }

  get enabled() {
    return this.siteSettings.command_center_enabled && this.currentUser?.admin;
  }

  get filter() {
    return this.args.outletArgs.filter ?? "";
  }

  get commandRows() {
    return matchCommands(this.filter, this.catalog);
  }

  // The full catalog, shown as a browse list before the admin types anything.
  get browseRows() {
    return this.catalog.map((command) => ({
      id: command.id,
      label: command.title,
      description: command.description,
      icon: command.icon,
    }));
  }

  // Inline on the dashboard the palette stays collapsed until the admin types —
  // no always-open browse list or intro pushing the dashboard down.
  get isDashboard() {
    return this.args.outletArgs.context === "dashboard";
  }

  // Browse everything when the query is too short to match; otherwise filter.
  // The browse list is a modal affordance only (skipped on the dashboard).
  get displayedCommands() {
    if (this.filter.trim().length >= 2) {
      return this.commandRows;
    }
    return this.isDashboard ? [] : this.browseRows;
  }

  // Before the admin types, show the intro so it's clear the palette searches
  // everything (settings, pages, reports) — not just commands.
  get showIntro() {
    return !this.isDashboard && this.filter.trim().length === 0;
  }

  @action
  onFilterChange() {
    if (this.activeCommand) {
      this.clearPlan();
    }
    discourseDebounce(this, this.searchUsers, INPUT_DELAY);
  }

  @action
  async searchUsers() {
    const term = this.filter.trim();
    // Only surface user quick actions for a plain name lookup ("alex"), not for
    // multi-word command strings like "suspend alex 3 weeks".
    if (term.length < 2 || term.includes(" ")) {
      this.userResults = [];
      return;
    }

    try {
      const users = await ajax("/admin/users/list/active.json", {
        data: { filter: term, order: "created", asc: false },
      });
      this.userResults = (users || []).slice(0, 6).map((user) => ({
        username: user.username,
        name: user.name,
        url: getURL(`/admin/users/${user.id}/${user.username}`),
      }));
    } catch {
      this.userResults = [];
    }
  }

  @action
  selectCommand(row) {
    this.activeCommand = { commandId: row.id, text: this.filter };
    document.body.classList.add(PLAN_ACTIVE_CLASS);
  }

  @action
  clearPlan() {
    this.activeCommand = null;
    document.body.classList.remove(PLAN_ACTIVE_CLASS);
  }

  <template>
    {{#if this.enabled}}
      <div class="command-center" {{didUpdate this.onFilterChange this.filter}}>
        {{#if this.activeCommand}}
          <AdminCommandPlanCard
            @result={{this.activeCommand}}
            @back={{this.clearPlan}}
            @closeModal={{@outletArgs.closeModal}}
          />
        {{else}}
          {{#if this.showIntro}}
            <div class="command-center__intro">
              <p class="command-center__eyebrow">{{i18n
                  "command_center.subtitle"
                }}</p>
              <p class="command-center__instructions">{{i18n
                  "command_center.instructions"
                }}</p>
            </div>
          {{/if}}

          {{#if this.displayedCommands.length}}
            <div class="command-center__group" data-group="commands">
              <h2 class="command-center__group-header">
                {{i18n "command_center.groups.commands"}}
              </h2>
              {{#each this.displayedCommands as |row|}}
                <button
                  type="button"
                  class="command-center__result"
                  {{on "click" (fn this.selectCommand row)}}
                >
                  {{#if row.icon}}{{dIcon row.icon}}{{/if}}
                  <span
                    class="command-center__result-label"
                  >{{row.label}}</span>
                  {{#if row.description}}
                    <span
                      class="command-center__result-desc"
                    >{{row.description}}</span>
                  {{/if}}
                </button>
              {{/each}}
            </div>
          {{/if}}

          {{#if this.userResults.length}}
            <div class="command-center__group" data-group="user_quick_actions">
              <h2 class="command-center__group-header">
                {{i18n "command_center.groups.user_quick_actions"}}
              </h2>
              {{#each this.userResults as |user|}}
                <a href={{user.url}} class="command-center__result">
                  {{dIcon "user"}}
                  <span
                    class="command-center__result-label"
                  >{{user.username}}</span>
                  {{#if user.name}}
                    <span
                      class="command-center__result-desc"
                    >{{user.name}}</span>
                  {{/if}}
                </a>
              {{/each}}
            </div>
          {{/if}}

          {{! Labels the core admin-search results rendered directly below. }}
          {{#if @outletArgs.hasResults}}
            <h2
              class="command-center__group-header command-center__search-results-header"
            >
              {{i18n "command_center.groups.search_results"}}
            </h2>
          {{/if}}
        {{/if}}
      </div>
    {{/if}}
  </template>
}
