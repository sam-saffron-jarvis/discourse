# frozen_string_literal: true

module DiscourseAi
  module Summarization
    module LatestQueries
      if defined?(Qsql)
        extend Qsql::Queries

        Gists = tuples <<~SQL
          SELECT gist.target_id AS topic_id, gist.locale, gist.summarized_text
          FROM ai_agents agent
          LEFT JOIN ai_summaries gist
            ON gist.target_type = 'Topic' AND gist.summary_type = 1
              AND gist.target_id = ANY(:topic_ids) AND gist.locale IS NOT NULL
          WHERE agent.id = :agent_id AND agent.allowed_group_ids && :group_ids
        SQL
      end
    end
  end
end
