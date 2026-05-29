# frozen_string_literal: true

RSpec.describe DiscourseCommandCenter::CommandsController do
  fab!(:admin)
  fab!(:target) { Fabricate(:user, username: "bob") }

  before { SiteSetting.command_center_enabled = true }

  it "is not accessible to anonymous users" do
    post "/admin/command-center/plan.json",
         params: {
           command_id: "suspend_user",
           text: "ban bob 3 weeks"
         }

    expect(response.status).to be_in([403, 404])
  end

  context "when signed in as an admin" do
    before { sign_in(admin) }

    describe "#catalog" do
      it "lists the available commands with translated titles" do
        get "/admin/command-center/catalog.json"

        expect(response.status).to eq(200)
        expect(
          response.parsed_body["commands"].map { |command| command["id"] }
        ).to include("suspend_user")
      end
    end

    describe "#plan" do
      it "returns every param as an editable field, pre-filling detected values" do
        post "/admin/command-center/plan.json",
             params: {
               command_id: "suspend_user",
               text: "ban bob 3 weeks"
             }

        expect(response.status).to eq(200)
        body = response.parsed_body
        expect(body["command_id"]).to eq("suspend_user")

        fields = body["fields"].index_by { |field| field["name"] }
        expect(fields.keys).to contain_exactly(
          "user",
          "reason",
          "suspend_until"
        )
        # The user + duration were detected and pre-filled (the duration as an
        # ISO timestamp the calendar can edit, with the raw phrase kept as the
        # "detected from" token)...
        expect(fields["user"]["value"]).to be_present
        expect(fields["user"]["source_token"]).to eq("bob")
        expect(fields["suspend_until"]["source_token"]).to eq("3 weeks")
        expect(Time.zone.parse(fields["suspend_until"]["value"])).to be_within(
          1.day
        ).of(3.weeks.from_now)
        # ...but the reason wasn't, so it's an empty required field.
        expect(fields["reason"]["value"]).to be_blank
        expect(fields["reason"]["required"]).to eq(true)

        # Incomplete command: the verdict is pending, not a denial, so the UI
        # shows the form rather than a permission warning.
        expect(body["complete"]).to eq(false)
        expect(body["blocked"]).to eq(false)
        expect(body["guardian_allowed"]).to eq(true)
      end

      it "marks a fully-resolved but disallowed command as blocked" do
        other_admin = Fabricate(:admin)

        post "/admin/command-center/plan.json",
             params: {
               command_id: "suspend_user",
               params: {
                 user: other_admin.id,
                 reason: "nope",
                 suspend_until: 3.weeks.from_now.iso8601
               }
             }

        expect(response.status).to eq(200)
        body = response.parsed_body
        expect(body["complete"]).to eq(true)
        expect(body["blocked"]).to eq(true)
        expect(body["guardian_allowed"]).to eq(false)
      end

      it "surfaces a blocking check hit when the target is already suspended" do
        target.update!(
          suspended_at: Time.zone.now,
          suspended_till: 1.day.from_now
        )

        post "/admin/command-center/plan.json",
             params: {
               command_id: "suspend_user",
               text: "ban bob 3 weeks"
             }

        expect(response.status).to eq(200)
        hit = response.parsed_body["hits"].first
        expect(hit["message"]).to match(/already suspended/)
        expect(hit["blocking"]).to eq(true)
      end

      it "has no hits when the target is not suspended" do
        post "/admin/command-center/plan.json",
             params: {
               command_id: "suspend_user",
               text: "ban bob 3 weeks"
             }

        expect(response.parsed_body["hits"]).to eq([])
      end
    end

    describe "#execute" do
      it "suspends the user and writes a staff action log entry" do
        expect do
          post "/admin/command-center/execute.json",
               params: {
                 command_id: "suspend_user",
                 params: {
                   user: target.id,
                   suspend_until: 3.weeks.from_now.iso8601,
                   reason: "spam"
                 }
               }
        end.to change {
          UserHistory.where(action: UserHistory.actions[:suspend_user]).count
        }.by(1)

        expect(response.status).to eq(200)
        expect(target.reload).to be_suspended

        # The success payload links back to the affected user so the result is
        # clickable rather than a dead-end confirmation.
        data = response.parsed_body["data"]
        expect(data["url"]).to eq(
          "/admin/users/#{target.id}/#{target.username}"
        )
        expect(data["label"]).to eq("@#{target.username}")
      end

      it "returns a link to the created category" do
        post "/admin/command-center/execute.json",
             params: {
               command_id: "create_category",
               params: {
                 name: "Foo"
               }
             }

        expect(response.status).to eq(200)
        category = Category.find_by(name: "Foo")
        data = response.parsed_body["data"]
        expect(data["url"]).to eq("/c/#{category.slug}/#{category.id}")
        expect(data["label"]).to eq("Foo")
      end

      it "refuses to run when a blocking check hits (already suspended)" do
        target.update!(
          suspended_at: Time.zone.now,
          suspended_till: 1.day.from_now
        )
        original_till = target.suspended_till

        post "/admin/command-center/execute.json",
             params: {
               command_id: "suspend_user",
               params: {
                 user: target.id,
                 suspend_until: 3.weeks.from_now.iso8601,
                 reason: "spam"
               }
             }

        expect(response.status).to eq(409)
        expect(response.parsed_body["errors"].join).to match(
          /already suspended/
        )
        # The blocking check short-circuits before the service runs.
        expect(target.reload.suspended_till).to be_within(1.second).of(
          original_till
        )
      end

      it "surfaces a contract validation error with a 422" do
        post "/admin/command-center/execute.json",
             params: {
               command_id: "suspend_user",
               params: {
                 user: target.id,
                 suspend_until: 3.weeks.from_now.iso8601,
                 reason: "x" * 400
               }
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].join).to match(/too long/)
      end

      it "returns a redirect directive for grant_admin without mutating state" do
        expect do
          post "/admin/command-center/execute.json",
               params: {
                 command_id: "grant_admin",
                 params: {
                   user: target.id
                 }
               }
        end.not_to change { target.reload.admin? }

        expect(response.status).to eq(200)
        expect(response.parsed_body["directive"]["type"]).to eq("route")
      end

      it "is forbidden when the guardian denies the action" do
        other_admin = Fabricate(:admin)

        post "/admin/command-center/execute.json",
             params: {
               command_id: "suspend_user",
               params: {
                 user: other_admin.id,
                 suspend_until: 3.weeks.from_now.iso8601,
                 reason: "no"
               }
             }

        expect(response.status).to eq(403)
      end
    end
  end
end
