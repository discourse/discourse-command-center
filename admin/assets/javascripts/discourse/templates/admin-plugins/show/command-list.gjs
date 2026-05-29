import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="command-center-admin">
    <p class="command-center-admin__intro">
      {{i18n "command_center.admin.intro"}}
    </p>

    <ul class="command-center-admin__list">
      {{#each @controller.model.commands as |command|}}
        <li class="command-center-admin__item">
          <div class="command-center-admin__title">
            {{#if command.icon}}{{dIcon command.icon}}{{/if}}
            <span>{{command.title}}</span>
          </div>

          {{#if command.description}}
            <p class="command-center-admin__desc">{{command.description}}</p>
          {{/if}}

          <div class="command-center-admin__meta">
            <span class="command-center-admin__label">
              {{i18n "command_center.admin.triggers"}}
            </span>
            {{#each command.triggers as |trigger|}}
              <code class="command-center-admin__chip">{{trigger}}</code>
            {{/each}}
          </div>

          {{#if command.params.length}}
            <div class="command-center-admin__meta">
              <span class="command-center-admin__label">
                {{i18n "command_center.admin.params"}}
              </span>
              {{#each command.params as |param|}}
                <code class="command-center-admin__chip">{{param.name}}{{if
                    param.required
                    "*"
                  }}</code>
              {{/each}}
            </div>
          {{/if}}
        </li>
      {{/each}}
    </ul>
  </div>
</template>
