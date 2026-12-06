# frozen_string_literal: true

module Boards
  module LatestQueries
    if defined?(Qsql)
      extend Qsql::Queries

      TopicCards = many <<~SQL
        SELECT cards.topic_id, cards.id AS card_id, boards.id AS board_id,
               boards.name AS board_name, boards.slug AS board_slug,
               columns.id AS column_id,
               columns.title AS column_title, columns.color AS column_color,
               columns.icon AS column_icon
        FROM discourse_kanban_cards cards
        JOIN discourse_kanban_boards boards ON boards.id = cards.board_id
        JOIN discourse_kanban_columns columns ON columns.id = cards.column_id
        WHERE cards.card_type = 1 AND cards.topic_id = ANY(:topic_ids)
          AND EXISTS (
            SELECT 1
            FROM access_control_lists acl
            WHERE acl.target_id = boards.id AND acl.target_type = 'Boards::Board'
              AND (
                (acl.permission IN ('view', 'edit', 'manage', 'owner') AND (
                  acl.allowed_user_ids @> ARRAY[:viewer_id]::bigint[] OR
                  acl.allowed_group_ids && :viewer_group_ids
                )) OR
                (acl.permission IN ('view', 'owner') AND acl.allowed_group_ids && :anonymous_group_ids)
              )
          )
        ORDER BY columns.position, columns.id, cards.id
      SQL
    end
  end
end
