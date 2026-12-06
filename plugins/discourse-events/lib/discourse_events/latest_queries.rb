# frozen_string_literal: true

require "qsql"

module DiscourseEvents
  module LatestQueries
    extend Qsql::Queries

    TopicFields = tuples <<~SQL
      SELECT topic_id, name, value
      FROM topic_custom_fields
      WHERE topic_id = ANY(:topic_ids) AND name = ANY(:names)
      ORDER BY id
    SQL
  end
end
