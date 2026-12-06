# frozen_string_literal: true

# Request-local read source. The caller retains ownership of the connection.
module TopicListData
  Extension = Struct.new(:name, :loader, :fields, :plugin, :ported_hooks)

  def self.db = Thread.current[:topic_list_data_db]
  def self.active? = !db.nil?

  def self.with_db(connection)
    previous = db
    Thread.current[:topic_list_data_db] = connection
    yield
  ensure
    Thread.current[:topic_list_data_db] = previous
  end

  def self.load_queries!
    Dir[File.join(__dir__, "topic_list_data", "*_queries.rb")].sort.each { |file| require file }
  end

  def self.extensions = (@extensions ||= {})

  def self.register(name, loader:, fields:, plugin: nil, ported_hooks: [])
    raise ArgumentError, "Topic list extension names must be symbols" unless name.is_a?(Symbol)
    raise ArgumentError, "Topic list extension already registered: #{name}" if extensions.key?(name)
    if !fields.all?(Symbol) || fields.uniq != fields
      raise ArgumentError, "#{name}: declare unique topic list fields as symbols"
    end
    if ported_hooks.any? && plugin.nil?
      raise ArgumentError, "#{name}: ported topic list hooks require a plugin owner"
    end
    overlap = fields & (Renderer::CORE_TOPIC_FIELDS + extensions.values.flat_map(&:fields))
    raise ArgumentError, "Topic list fields already reserved: #{overlap.join(", ")}" if overlap.any?

    @ordered_plugin_fields = nil
    extensions[name] = Extension.new(
      name,
      loader,
      fields.dup.freeze,
      plugin,
      ported_hooks.dup.freeze,
    ).freeze
    Compatibility.hooks_changed! if ported_hooks.any?
  end

  def self.reject_undeclared_field!(name, key)
    message = "Topic list extension #{name} returned undeclared field #{key.inspect}"
    raise ArgumentError, message if Rails.env.local?

    @logged_undeclared_fields ||= Set.new
    Rails.logger.warn(message) if @logged_undeclared_fields.add?([name, key])
  end

  # Serializer metadata determines legacy order once; its methods never run on rows.
  def self.ordered_plugin_fields
    @ordered_plugin_fields ||=
      begin
        declared = extensions.values.flat_map(&:fields)
        legacy = TopicListItemSerializer._attributes.keys & declared
        (legacy | declared).freeze
      end
  end
end
