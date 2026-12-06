# frozen_string_literal: true

module DiscourseSolved
  module LatestQueries
    if defined?(Qsql)
      extend Qsql::Queries

      AnswerAuthors = tuples <<~SQL
        SELECT DISTINCT solved.topic_id, posts.user_id
        FROM discourse_solved_solved_topics solved
        JOIN discourse_solved_topic_answers answers ON answers.solved_topic_id = solved.id
        LEFT JOIN posts ON posts.id = answers.answer_post_id
        WHERE solved.topic_id = ANY(:topic_ids)
      SQL

      CategoryFields = tuples <<~SQL
        SELECT category_id,
               COUNT(*) FILTER (WHERE name = :empty_box) = 1
                 AND BOOL_OR(name = :empty_box AND value = 'true') AS show_empty_box,
               BOOL_OR(name = :enable_answers AND value = 'true') AS enable_answers
        FROM category_custom_fields
        WHERE category_id = ANY(:category_ids) AND name IN (:empty_box, :enable_answers)
        GROUP BY category_id
      SQL

      TopicsWithSolvedTags = column <<~SQL
        SELECT DISTINCT topic_tags.topic_id
        FROM topic_tags
        JOIN tags ON tags.id = topic_tags.tag_id
        WHERE topic_tags.topic_id = ANY(:topic_ids) AND tags.name = ANY(:names)
      SQL
    end
  end
end
