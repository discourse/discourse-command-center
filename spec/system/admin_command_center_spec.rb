# frozen_string_literal: true

describe "Admin command center" do
  fab!(:admin)
  fab!(:bob) { Fabricate(:user, username: "bob") }

  let(:search_modal) { PageObjects::Modals::AdminSearch.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before do
    SiteSetting.command_center_enabled = true
    sign_in(admin)
  end

  it "suspends a user end to end through plan mode" do
    visit "/admin"
    sidebar.click_search_input

    search_modal.search("suspend bob spam 3 weeks")

    expect(page).to have_css(
      ".command-center__group[data-group='commands']",
      text: I18n.t("command_center.commands.suspend_user.title")
    )

    find(
      ".command-center__group[data-group='commands'] .command-center__result"
    ).click

    expect(page).to have_css(".admin-command-plan", text: "bob")
    find(".admin-command-plan .form-kit__button.btn-primary").click

    expect(page).to have_css(".admin-command-plan__success")
    expect(bob.reload).to be_suspended
  end

  it "routes to the user's admin page for grant admin without mutating state" do
    visit "/admin"
    sidebar.click_search_input

    search_modal.search("grant admin to bob")
    find(
      ".command-center__group[data-group='commands'] .command-center__result"
    ).click
    find(".admin-command-plan .form-kit__button.btn-primary").click

    expect(page).to have_current_path("/admin/users/#{bob.id}/bob")
    expect(bob.reload).not_to be_admin
  end
end
