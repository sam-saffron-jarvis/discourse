# frozen_string_literal: true

# Request-local read source. The caller retains ownership of the connection.
module TopicListData
  Extension = Struct.new(:name, :loader, :fields)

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

  def self.register(name, loader:, fields:)
    overlap = extensions.values.reject { |extension| extension.name == name }.flat_map(&:fields) & fields
    raise ArgumentError, "Topic list fields already registered: #{overlap.join(", ")}" if overlap.present?

    extensions[name] = Extension.new(name, loader, fields.freeze).freeze
  end
end
