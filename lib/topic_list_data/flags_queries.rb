# frozen_string_literal: true

require "qsql"

module TopicListData
  module FlagsQueries
    extend Qsql::Queries

    AllFlags = tuples <<~SQL
      SELECT id, name, name_key, description, notify_type, auto_action_type, require_message,
             applies_to, position, enabled, score_type
      FROM flags ORDER BY position
    SQL
  end
end
