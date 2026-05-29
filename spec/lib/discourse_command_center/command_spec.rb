# frozen_string_literal: true

RSpec.describe DiscourseCommandCenter::Command do
  describe "checks" do
    it "returns hits with their blocking flag and ignores misbehaving checks" do
      # No identifier, so it stays out of the shared Registry; cleaned up below.
      command =
        Class.new(DiscourseCommandCenter::Command) do
          check { |r| "soft: #{r[:thing]}" if r[:thing] }
          check(blocking: true) { |r| "hard: #{r[:thing]}" if r[:thing] }
          check { |_r| nil }
          check { |_r| raise "boom" } # a misbehaving check must not break the plan
        end

      expect(command.run_checks(thing: "x")).to eq(
        [
          { message: "soft: x", blocking: false },
          { message: "hard: x", blocking: true }
        ]
      )
      expect(command.run_checks({})).to eq([])
    ensure
      DiscourseCommandCenter::Command.registered_classes.delete(command)
    end
  end

  describe "the service macro" do
    let(:command) { DiscourseCommandCenter::Commands::SuspendUser }

    it "derives required params from the wrapped service contract" do
      defs = command.params_defs

      expect(defs[:user].required?).to eq(true)
      expect(defs[:user].maps_to).to eq(:user_id)
      expect(defs[:reason].required?).to eq(true)
      expect(defs[:reason].type).to eq(:string)
      expect(defs[:suspend_until].required?).to eq(true)
    end

    it "lets a later param call override the imported type" do
      # user_id is :integer in the contract; the command retypes it to :user.
      expect(command.params_defs[:user].type).to eq(:user)
      # suspend_until is :datetime in the contract; retyped to :duration.
      expect(command.params_defs[:suspend_until].type).to eq(:duration)
    end

    it "derives an LLM tool definition from the same param defs" do
      tool = command.to_tool_definition

      expect(tool[:name]).to eq("suspend_user")
      expect(tool[:parameters].map { |param| param[:name] }).to contain_exactly(
        "user",
        "reason",
        "suspend_until"
      )
    end
  end
end

RSpec.describe DiscourseCommandCenter::Registry do
  it "registers the built-in commands" do
    expect(described_class.all.map(&:identifier)).to include(
      :suspend_user,
      :silence_user,
      :create_category,
      :grant_admin,
      :impersonate,
      :create_group
    )
  end

  it "finds commands by trigger word" do
    expect(described_class.match_trigger("ban").map(&:identifier)).to include(
      :suspend_user
    )
    expect(described_class.find(:create_group).identifier).to eq(:create_group)
  end

  it "exposes a translated catalog for the client matcher" do
    entry =
      described_class.catalog.find { |command| command[:id] == :suspend_user }

    expect(entry[:title]).to eq(
      I18n.t("command_center.commands.suspend_user.title")
    )
    expect(entry[:triggers]).to include("ban")
  end

  it "includes another plugin's command and gates it on that plugin" do
    # An external command subclasses Command (anonymous here, so its ungated
    # `inherited` registration is ignored — it's outside the plugin namespace).
    external =
      Class.new(DiscourseCommandCenter::Command) do
        identifier :external_demo
        title "command_center.commands.suspend_user.title"
        triggers "externaldemo"
      end

    DiscoursePluginRegistry.register_command_center_command(
      external,
      stub(enabled?: true),
    )
    expect(described_class.all).to include(external)

    # …and it disappears when the contributing plugin is disabled.
    DiscoursePluginRegistry._raw_command_center_commands.clear
    DiscoursePluginRegistry.register_command_center_command(
      external,
      stub(enabled?: false),
    )
    expect(described_class.all).not_to include(external)
  ensure
    DiscoursePluginRegistry._raw_command_center_commands.clear
    DiscourseCommandCenter::Command.registered_classes.delete(external)
  end
end
