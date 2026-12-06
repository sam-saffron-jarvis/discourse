# frozen_string_literal: true

module TopicListData
  module CategoriesQueries
    if defined?(Qsql)
      extend Qsql::Queries

      PageCategories = many <<~SQL
        SELECT id, name, slug, color, text_color, parent_category_id, read_restricted,
               style_type, icon, emoji
        FROM categories WHERE id = ANY(:ids)
          OR id IN (SELECT parent_category_id FROM categories WHERE id = ANY(:ids))
      SQL

      CategoryUsers = many <<~SQL
        SELECT category_id, notification_level FROM category_users
        WHERE user_id = :viewer AND category_id = ANY(:ids)
      SQL

      # Explicit settings override parents; absence inherits the nearest setting.
      Notifications = many <<~SQL
        SELECT c.id AS category_id, cu.notification_level,
               COALESCE(cu.notification_level, pu.notification_level, /*grandparent_level*/ :default_level) AS effective_level
        FROM categories c
        LEFT JOIN category_users cu ON cu.category_id = c.id AND cu.user_id = :viewer
        LEFT JOIN category_users pu ON pu.category_id = c.parent_category_id AND pu.user_id = :viewer
        /*grandparent_join*/
      SQL
      Notifications.optional :three_levels,
                             grandparent_level: "gu.notification_level,",
                             grandparent_join: <<~SQL
                               LEFT JOIN categories p ON p.id = c.parent_category_id
                               LEFT JOIN category_users gu ON gu.category_id = p.parent_category_id AND gu.user_id = :viewer
                             SQL
      ThreeLevelNotifications = Notifications.variant(:three_levels)
    end
  end
end
