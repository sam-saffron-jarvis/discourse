# frozen_string_literal: true

module DiscourseTopicVoting
  module LatestQueries
    if defined?(Qsql)
      extend Qsql::Queries

      VotableTopics = many <<~SQL
        SELECT topics.id AS topic_id, COALESCE(counts.votes_count, 0) AS vote_count,
               EXISTS (
                 SELECT 1
                 FROM topic_voting_votes votes
                 WHERE votes.topic_id = topics.id AND votes.user_id = :viewer_id
               ) AS user_voted
        FROM topics
        JOIN categories ON categories.id = topics.category_id
        JOIN topic_voting_category_settings settings ON settings.category_id = categories.id
        LEFT JOIN topic_voting_topic_vote_count counts ON counts.topic_id = topics.id
        WHERE topics.id = ANY(:topic_ids) AND topics.archetype = :regular_archetype
          AND categories.topic_id IS DISTINCT FROM topics.id
      SQL
    end
  end
end
