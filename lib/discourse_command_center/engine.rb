# frozen_string_literal: true

module ::DiscourseCommandCenter
  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace DiscourseCommandCenter
    config.autoload_paths << File.join(config.root, "lib")
  end
end
