import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminSearch from "discourse/admin/components/admin-search";
import { i18n } from "discourse-i18n";

// Renders the command center inline at the top of the admin dashboard, using
// the same AdminSearch component the cmd+/ modal uses (in "dashboard" context,
// so it stays collapsed until the admin types).
export default class CommandCenterDashboard extends Component {
  @service siteSettings;
  @service currentUser;

  get enabled() {
    return this.siteSettings.command_center_enabled && this.currentUser?.admin;
  }

  <template>
    {{#if this.enabled}}
      <div class="command-center-dashboard">
        <p class="command-center-dashboard__eyebrow">
          {{i18n "command_center.title"}}
        </p>
        <h2 class="command-center-dashboard__heading">
          {{i18n "command_center.subtitle"}}
        </h2>
        <p class="command-center-dashboard__instructions">
          {{i18n "command_center.instructions"}}
        </p>

        <AdminSearch @context="dashboard" />
      </div>
    {{/if}}
  </template>
}
