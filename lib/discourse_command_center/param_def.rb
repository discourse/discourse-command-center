# frozen_string_literal: true

module ::DiscourseCommandCenter
  # Declarative description of a single command parameter. The same definition
  # drives deterministic parsing, the plan/missing-param schema sent to the
  # client, server-side re-resolution at execute time, and (later) the LLM tool
  # schema.
  class ParamDef
    attr_reader :name, :type, :labels, :enum, :maps_to, :default

    def initialize(
      name:,
      type:,
      required: false,
      labels: [],
      enum: nil,
      maps_to: nil,
      default: nil
    )
      @name = name.to_sym
      @type = type.to_sym
      @required = required
      @labels = Array(labels).map { |l| l.to_s.downcase }
      @enum = enum
      @maps_to = (maps_to || name).to_sym
      @default = default
    end

    def required?
      @required
    end

    def param_type
      DiscourseCommandCenter::ParamTypes.lookup(type)
    end

    # Returns a copy with the given attributes overridden. `nil` means "keep the
    # current value", so a later `param` call only changes what it specifies.
    def merge(
      type: nil,
      required: nil,
      labels: nil,
      enum: nil,
      maps_to: nil,
      default: nil
    )
      self.class.new(
        name: name,
        type: type || self.type,
        required: required.nil? ? required? : required,
        labels: labels.nil? ? self.labels : labels,
        enum: enum.nil? ? self.enum : enum,
        maps_to: maps_to || self.maps_to,
        default: default.nil? ? self.default : default
      )
    end
  end
end
