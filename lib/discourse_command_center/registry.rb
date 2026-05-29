# frozen_string_literal: true

module ::DiscourseCommandCenter
  # Collects the available commands:
  #
  # - this plugin's own commands, which self-register via Command.inherited
  #   (filtered to the DiscourseCommandCenter::Commands namespace so a subclass
  #   defined by another plugin isn't picked up through this ungated path), and
  # - commands contributed by other plugins through
  #   DiscoursePluginRegistry.command_center_commands, which is a *filtered*
  #   register — entries are dropped automatically when the contributing plugin
  #   is disabled.
  #
  # Deduplicated by identifier, newest registration wins (keeps code reload in
  # development sane).
  module Registry
    OWN_NAMESPACE = "DiscourseCommandCenter::Commands::"

    def self.all
      own =
        DiscourseCommandCenter::Command.registered_classes.select do |klass|
          klass.name&.start_with?(OWN_NAMESPACE)
        end
      (own + DiscoursePluginRegistry.command_center_commands.to_a)
        .select { |klass| klass.identifier.present? }
        .reverse
        .uniq(&:identifier)
        .reverse
    end

    def self.find(identifier)
      identifier = identifier.to_sym
      all.find { |klass| klass.identifier == identifier }
    end

    def self.match_trigger(token)
      all.select { |klass| klass.matches_trigger?(token) }
    end

    def self.catalog
      all.map(&:to_catalog_entry)
    end
  end
end
