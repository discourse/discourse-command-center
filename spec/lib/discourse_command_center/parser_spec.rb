# frozen_string_literal: true

RSpec.describe DiscourseCommandCenter::Parser do
  fab!(:admin)
  fab!(:target) { Fabricate(:user, username: "bob") }
  let(:guardian) { admin.guardian }

  describe ".parse" do
    it "matches a trigger and fills a user + duration, leaving reason missing" do
      result =
        described_class.parse("ban bob 3 weeks", guardian: guardian)

      expect(result.command.identifier).to eq(:suspend_user)
      expect(result.values[:user]).to eq(target)
      expect(result.values[:suspend_until]).to be_within(1.day).of(
        3.weeks.from_now
      )
      expect(result.values).not_to have_key(:reason)
    end

    it "skips stopwords like 'to' when resolving a record param" do
      result =
        described_class.parse("grant admin to bob", guardian: guardian)

      expect(result.command.identifier).to eq(:grant_admin)
      expect(result.values[:user]).to eq(target)
    end

    it "extracts a quoted span as the category name" do
      result =
        described_class.parse(
          "create new category 'radios'",
          guardian: guardian
        )

      expect(result.command.identifier).to eq(:create_category)
      expect(result.values[:name]).to eq("radios")
    end

    it "does not let the duration number bleed into a free-text reason" do
      result =
        described_class.parse("suspend bob spam 2d", guardian: guardian)

      expect(result.values[:user]).to eq(target)
      expect(result.values[:suspend_until]).to be_within(1.hour).of(
        2.days.from_now
      )
      expect(result.values[:reason]).to eq("spam")
    end

    it "returns nil when no trigger matches" do
      expect(described_class.parse("hello there", guardian: guardian)).to be_nil
    end

    it "flags an ambiguous user when several usernames match" do
      # Use the username-prefix search path (the FTS index isn't populated for
      # fabricated users) so the ambiguity branch is exercised deterministically.
      SiteSetting.enable_names = false
      Fabricate(:active_user, username: "alex_one")
      Fabricate(:active_user, username: "alex_two")

      result = described_class.parse("suspend alex 1 week", guardian: guardian)

      expect(result.values).not_to have_key(:user)
      expect(result.ambiguous).to have_key(:user)
    end
  end

  describe ".parse_for" do
    let(:command) { DiscourseCommandCenter::Registry.find(:suspend_user) }

    it "strips the full trigger and fills the remaining args" do
      result =
        described_class.parse_for(
          command,
          "suspend bob spam",
          guardian: guardian
        )

      expect(result.values[:user]).to eq(target)
      expect(result.values[:reason]).to eq("spam")
    end

    it "ignores a partial trigger so it isn't bound as a param" do
      result = described_class.parse_for(command, "suspe", guardian: guardian)

      expect(result.values).to be_empty
      expect(result.leftover).to be_empty
    end

    it "ignores a partial trigger but keeps a real trailing arg" do
      result =
        described_class.parse_for(command, "ban bob", guardian: guardian)

      expect(result.values[:user]).to eq(target)
    end
  end

  describe "duration coercion (text field round-trip)" do
    it "coerces a relative phrase typed back into the field" do
      result = DiscourseCommandCenter::ParamTypes::Duration.coerce("3 weeks")
      expect(result[:value]).to be_within(1.hour).of(3.weeks.from_now)
    end

    it "coerces an absolute date" do
      result = DiscourseCommandCenter::ParamTypes::Duration.coerce("2026-06-01")
      expect(result[:value]).to eq(Time.zone.parse("2026-06-01"))
    end

    it "reports an error for gibberish" do
      expect(
        DiscourseCommandCenter::ParamTypes::Duration.coerce("nonsense")
      ).to have_key(:error)
    end
  end

  describe "duration parsing" do
    [
      ["3 weeks", 3.weeks],
      ["2d", 2.days],
      ["30min", 30.minutes],
      ["tomorrow", 1.day]
    ].each do |input, expected|
      it "parses #{input.inspect}" do
        result =
          described_class.parse("ban bob #{input}", guardian: guardian)
        expect(result.values[:suspend_until]).to be_within(1.hour).of(
          expected.from_now
        )
      end
    end
  end
end
