# frozen_string_literal: true

module DiscourseReactions
  module TopicListQueries
    if defined?(Qsql)
      extend Qsql::Queries

      IgnoredUserIds = column <<~SQL
        SELECT u.id FROM users u JOIN ignored_users iu ON iu.ignored_user_id = u.id
        WHERE iu.user_id = :viewer_id
      SQL

      PostReactions = many <<~SQL
        SELECT r.post_id, r.reaction_value, r.reaction_users_count,
               viewer_reaction.created_at AS viewer_reacted_at,
               CASE WHEN cardinality(:ignored_user_ids::integer[]) = 0 THEN r.reaction_users_count
                    ELSE (SELECT COUNT(*)
                          FROM discourse_reactions_reaction_users ru
                          WHERE ru.reaction_id = r.id
                            AND (ru.user_id IS NULL OR NOT (ru.user_id = ANY(:ignored_user_ids))))
               END AS visible_count
        FROM discourse_reactions_reactions r
        LEFT JOIN discourse_reactions_reaction_users viewer_reaction
          ON viewer_reaction.reaction_id = r.id AND viewer_reaction.user_id = :viewer_id
        WHERE r.post_id = ANY(:post_ids)
        ORDER BY r.id
      SQL

      # An accompanying like counts as a participant but not as a second emoji.
      # Include historical reactions even if their emoji is no longer available.
      PostReactionSummary = many <<~SQL
        WITH post_likes AS (
          SELECT post_id, user_id
          FROM post_actions
          WHERE post_id = ANY(:post_ids) AND post_action_type_id = :like_type AND deleted_at IS NULL
            AND NOT (user_id = ANY(:ignored_user_ids))
        ), reaction_members AS (
          SELECT r.post_id, r.reaction_value, ru.user_id
          FROM discourse_reactions_reactions r
          JOIN discourse_reactions_reaction_users ru ON ru.reaction_id = r.id
          WHERE r.post_id = ANY(:post_ids) AND NOT (ru.user_id = ANY(:ignored_user_ids))
        ), reactors AS (
          SELECT post_id, user_id FROM post_likes
          UNION
          SELECT post_id, user_id FROM reaction_members
        ), user_counts AS (
          SELECT post_id, COUNT(user_id) AS reaction_users_count FROM reactors GROUP BY post_id
        ), plain_likes AS (
          SELECT l.post_id, COUNT(*) AS likes_count
          FROM post_likes l
          WHERE NOT EXISTS (
            SELECT 1 FROM reaction_members rm
            WHERE rm.post_id = l.post_id AND rm.user_id = l.user_id
              AND (rm.reaction_value = :main_reaction OR (
                rm.reaction_value != :main_reaction AND NOT (rm.reaction_value = ANY(:excluded))
              ))
          )
          GROUP BY l.post_id
        ), viewer_actions AS (
          SELECT DISTINCT ON (post_id, post_action_type_id) post_id, post_action_type_id, created_at
          FROM post_actions
          WHERE post_id = ANY(:post_ids) AND user_id = :viewer_id AND deleted_at IS NULL
            AND post_action_type_id IN (:like_type, :toggle_type)
          ORDER BY post_id, post_action_type_id, id
        )
        SELECT p.id AS post_id, uc.reaction_users_count, pl.likes_count,
               viewer_like.created_at AS "viewer_liked_at?",
               viewer_toggle.created_at AS "viewer_toggled_at?"
        FROM posts p
        LEFT JOIN user_counts uc ON uc.post_id = p.id
        LEFT JOIN plain_likes pl ON pl.post_id = p.id
        LEFT JOIN viewer_actions viewer_like ON viewer_like.post_id = p.id
          AND viewer_like.post_action_type_id = :like_type
        LEFT JOIN viewer_actions viewer_toggle ON viewer_toggle.post_id = p.id
          AND viewer_toggle.post_action_type_id = :toggle_type
        WHERE p.id = ANY(:post_ids)
      SQL

      CustomEmojiNames = column <<~SQL
        SELECT name FROM custom_emojis WHERE name = ANY(:names)
      SQL
    end
  end
end
