import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import DiscourseURL from "discourse/lib/url";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import UserChooser from "discourse/select-kit/components/user-chooser";
import { and, eq, not } from "discourse/truth-helpers";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Maps a param's control type to the FormKit field type used to edit it.
const FK_TYPES = {
  text: "input",
  textarea: "textarea",
  number: "input-number",
  toggle: "toggle",
  select: "select",
  duration: "calendar",
  date: "calendar",
};

const CHOOSER_CONTROLS = ["user", "category", "group"];

const PLAN_URL = "/admin/command-center/plan";
const EXECUTE_URL = "/admin/command-center/execute";

// Plan-mode card: shows what a command will do. Detected params render as
// pills (click to edit); empty/required params render their editor directly.
// Nothing executes until the admin confirms, and the server re-resolves +
// re-authorizes regardless.
export default class AdminCommandPlanCard extends Component {
  @tracked plan = null;
  @tracked loading = true;
  @tracked submitting = false;
  @tracked done = false;
  @tracked successMessage = null;
  @tracked resultUrl = null;
  @tracked resultLabel = null;
  @tracked errors = [];
  @tracked editing = new Set();

  formData = {};

  constructor() {
    super(...arguments);
    this.loadPlan();
  }

  @action
  async loadPlan() {
    this.loading = true;
    this.errors = [];
    try {
      this.plan = await ajax(PLAN_URL, {
        type: "POST",
        data: {
          command_id: this.args.result.commandId,
          text: this.args.result.text,
        },
      });
      this.formData = this.#seedFormData(this.plan);
    } catch (error) {
      this.errors = extractErrors(error);
    } finally {
      this.loading = false;
    }
  }

  get fields() {
    return (this.plan?.fields || []).map((field) => {
      const isChooser = CHOOSER_CONTROLS.includes(field.control);
      return {
        name: field.name,
        title: field.title,
        control: field.control,
        required: field.required,
        human: field.human,
        sourceToken: field.source_token,
        isChooser,
        apiType: isChooser ? "custom" : FK_TYPES[field.control] || "input",
        // Show the editable control directly when there's nothing detected yet
        // or the admin clicked the pill to edit it.
        showControl: !hasValue(field.value) || this.editing.has(field.name),
      };
    });
  }

  get hits() {
    return this.plan?.hits || [];
  }

  // A blocking hit (e.g. "already suspended") disables Confirm, just like a
  // permission denial.
  get blockedByHit() {
    return this.hits.some((hit) => hit.blocking);
  }

  get cannotConfirm() {
    return this.plan?.blocked || this.blockedByHit;
  }

  @action
  edit(name) {
    this.editing = new Set(this.editing).add(name);
  }

  @action
  async confirm(data) {
    this.submitting = true;
    this.errors = [];

    const params = {};
    for (const [key, value] of Object.entries(data || {})) {
      let scalar = Array.isArray(value) ? value[0] : value;
      if (scalar instanceof Date) {
        scalar = scalar.toISOString();
      }
      params[key] = scalar;
    }

    try {
      const result = await ajax(EXECUTE_URL, {
        type: "POST",
        data: { command_id: this.plan.command_id, params },
      });
      this.#handleSuccess(result);
    } catch (error) {
      this.errors = extractErrors(error);
    } finally {
      this.submitting = false;
    }
  }

  #handleSuccess(result) {
    const directive = result.directive;

    if (directive?.type === "route") {
      this.args.closeModal?.();
      DiscourseURL.routeTo(directive.url);
      return;
    }

    if (directive?.type === "ajax_then_redirect") {
      ajax(directive.url, {
        type: directive.method || "POST",
        data: directive.data,
      }).finally(() => {
        window.location = directive.redirect || "/";
      });
      return;
    }

    this.done = true;
    this.successMessage = result.message || i18n("command_center.plan.success");
    // A command can hand back where it landed (e.g. the new category) so the
    // success state links straight to the result instead of just "Close".
    this.resultUrl = result.data?.url ?? null;
    this.resultLabel = result.data?.label ?? null;
  }

  // Splits the success message so the affected entity renders as an inline link
  // (replacing the quotes that wrap it), e.g.
  //   Create a new category named “foo”.  ->  ...named <a>foo</a>.
  // Falls back to null (plain message + "View" button) when there's no link or
  // the label isn't present verbatim in the message.
  get resultSegments() {
    if (!this.resultUrl || !this.resultLabel || !this.successMessage) {
      return null;
    }

    const message = this.successMessage;
    const index = message.indexOf(this.resultLabel);
    if (index === -1) {
      return null;
    }

    let start = index;
    let end = index + this.resultLabel.length;

    // Drop the quotes around the label, but only when they wrap it on both
    // sides (so an unquoted "@username" mention is left intact).
    const quotes = ["“", "”", '"', "'"];
    if (quotes.includes(message[start - 1]) && quotes.includes(message[end])) {
      start -= 1;
      end += 1;
    }

    return {
      before: message.slice(0, start),
      label: this.resultLabel,
      after: message.slice(end),
    };
  }

  get viewHref() {
    return this.resultUrl ? getURL(this.resultUrl) : null;
  }

  @action
  viewResult(event) {
    event?.preventDefault?.();
    this.args.closeModal?.();
    DiscourseURL.routeTo(this.resultUrl);
  }

  #seedFormData(plan) {
    const data = {};
    for (const field of plan.fields) {
      if (hasValue(field.value)) {
        data[field.name] = field.value;
      }
    }
    return data;
  }

  <template>
    <div class="admin-command-plan">
      {{#if this.loading}}
        <DConditionalLoadingSpinner @condition={{true}} />
      {{else if this.done}}
        <div class="admin-command-plan__success">
          {{dIcon "check"}}
          {{#if this.resultSegments}}
            <span class="admin-command-plan__success-message">
              {{~this.resultSegments.before~}}
              <a
                href={{this.viewHref}}
                class="admin-command-plan__result-link"
                {{on "click" this.viewResult}}
              >{{this.resultSegments.label}}</a>
              {{~this.resultSegments.after~}}
            </span>
          {{else}}
            <span
              class="admin-command-plan__success-message"
            >{{this.successMessage}}</span>
          {{/if}}
          <div class="admin-command-plan__success-actions">
            {{#if (and this.resultUrl (not this.resultSegments))}}
              <DButton
                class="btn-primary"
                @action={{this.viewResult}}
                @label="command_center.plan.view"
              />
            {{/if}}
            <DButton
              class="btn-flat"
              @action={{@closeModal}}
              @label="command_center.plan.close"
            />
          </div>
        </div>
      {{else if this.plan}}
        <p class="admin-command-plan__preview">{{this.plan.preview}}</p>

        {{#if this.plan.blocked}}
          <div class="admin-command-plan__warning">
            {{i18n "command_center.plan.not_allowed"}}
          </div>
        {{/if}}

        {{#each this.hits as |hit|}}
          <div
            class="admin-command-plan__hit
              {{if hit.blocking 'admin-command-plan__hit--blocking'}}"
          >
            {{dIcon (if hit.blocking "ban" "circle-info")}}
            <span>{{hit.message}}</span>
          </div>
        {{/each}}

        {{#if this.errors.length}}
          <ul class="admin-command-plan__errors">
            {{#each this.errors as |error|}}
              <li>{{error}}</li>
            {{/each}}
          </ul>
        {{/if}}

        <Form @data={{this.formData}} @onSubmit={{this.confirm}} as |form|>
          {{#each this.fields as |field|}}
            <form.Field
              @name={{field.name}}
              @title={{field.title}}
              @type={{field.apiType}}
              @validation={{if field.required "required"}}
              as |fieldApi|
            >
              {{#if (not field.showControl)}}
                <button
                  type="button"
                  class="admin-command-plan__pill"
                  {{on "click" (fn this.edit field.name)}}
                >
                  <span class="admin-command-plan__pill-title">
                    {{field.title}}
                  </span>
                  <span class="admin-command-plan__pill-value">
                    {{field.human}}
                  </span>
                  {{#if field.sourceToken}}
                    <span class="admin-command-plan__pill-source">
                      {{i18n
                        "command_center.plan.detected_from"
                        token=field.sourceToken
                      }}
                    </span>
                  {{/if}}
                  {{dIcon "pencil" class="admin-command-plan__pill-edit"}}
                </button>
              {{else if field.isChooser}}
                <fieldApi.Control>
                  {{#if (eq field.control "user")}}
                    <UserChooser
                      @value={{fieldApi.value}}
                      @onChange={{fieldApi.set}}
                      @options={{hash maximum=1}}
                    />
                  {{else if (eq field.control "category")}}
                    <CategoryChooser
                      @value={{fieldApi.value}}
                      @onChange={{fieldApi.set}}
                    />
                  {{else if (eq field.control "group")}}
                    <GroupChooser
                      @value={{fieldApi.value}}
                      @onChange={{fieldApi.set}}
                    />
                  {{/if}}
                </fieldApi.Control>
              {{else}}
                <fieldApi.Control />
              {{/if}}
            </form.Field>
          {{/each}}

          <div class="admin-command-plan__actions">
            {{#if this.cannotConfirm}}
              <DButton
                @disabled={{true}}
                @label="command_center.plan.confirm"
                class="btn-primary"
              />
            {{else}}
              <form.Submit @label="command_center.plan.confirm" />
            {{/if}}
            <DButton
              class="btn-flat"
              @action={{@back}}
              @label="command_center.plan.back"
            />
          </div>
        </Form>
      {{/if}}
    </div>
  </template>
}

function hasValue(value) {
  if (value === null || value === undefined) {
    return false;
  }
  if (Array.isArray(value)) {
    return value.length > 0;
  }
  return value !== "";
}

function extractErrors(error) {
  const json = error?.jqXHR?.responseJSON;
  if (json?.errors?.length) {
    return json.errors;
  }
  if (json?.error) {
    return [json.error];
  }
  return [i18n("command_center.plan.failed")];
}
