# frozen_string_literal: true

module TopicListData
  module TopicsQueries
    if defined?(Qsql)
      extend Qsql::Queries

      fragment :pinned, <<~SQL
        t.pinned_globally AND t.pinned_at IS NOT NULL
          AND (t.pinned_at > tu.cleared_pinned_at OR tu.cleared_pinned_at IS NULL)
      SQL

      fragment :viewers_watch_category, <<~SQL
        OR t.category_id = ANY(:watched_categories)
      SQL

      # The eligible relation contains only IDs and sort keys. A page hydrates its
      # projection after the two bounded sorts. Later pages still discount pins.
      Latest = many <<~SQL
        WITH eligible AS (
          SELECT t.id, t.pinned_at, t.bumped_at, ({pinned}) AS pinned
          FROM topics t
          LEFT JOIN topic_users tu ON tu.topic_id = t.id AND tu.user_id = :viewer
          WHERE t.deleted_at IS NULL AND t.archetype <> 'private_message'
            AND COALESCE(tu.notification_level, 1) > 0
            /*restricted_categories*/
            /*visible_only*/
            /*no_definitions*/
            /*without_drafts*/
            /*category_mutes*/
            /*tag_mutes*/
        ), pins AS (
          SELECT id, pinned_at, bumped_at, pinned FROM eligible WHERE pinned
          ORDER BY pinned_at DESC LIMIT :per_page
        ), page_ids AS (
          (SELECT id, pinned_at, bumped_at, pinned FROM eligible WHERE NOT pinned
           ORDER BY bumped_at DESC LIMIT (:per_page /*first_page_limit*/)
           OFFSET GREATEST(:page_offset - (SELECT count(*) FROM pins), 0))
          /*first_page_pins*/
        )
        SELECT t.id, t.title, t.slug, t.fancy_title, t.created_at, t.last_posted_at,
               t.bumped_at, t.views, t.posts_count, t.reply_count, t.like_count,
               t.user_id, t.last_post_user_id, t.featured_user1_id, t.featured_user2_id,
               t.featured_user3_id, t.featured_user4_id, t.highest_post_number,
               t.highest_staff_post_number, t.category_id, t.visible, t.closed, t.archived,
               t.has_summary, t.archetype, t.subtype, t.pinned_at, t.pinned_globally,
               t.excerpt, t.featured_link, t.image_upload_id, t.visibility_reason_id, t.locale
        FROM page_ids p JOIN topics t ON t.id = p.id
        ORDER BY p.pinned DESC, CASE WHEN p.pinned THEN p.pinned_at ELSE p.bumped_at END DESC
      SQL

      Latest.row do
        def private_message? = false # Latest never selects private messages.
      end

      Latest.optional :restricted_categories, <<~SQL
        AND (t.category_id = ANY(:allowed_categories) OR NOT EXISTS (
          SELECT 1 FROM categories c WHERE c.id = t.category_id
        ))
      SQL
      Latest.optional :visible_only, "AND t.visible"
      Latest.optional :no_definitions, <<~SQL
        AND NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = t.category_id AND c.topic_id = t.id)
      SQL
      Latest.optional :without_drafts, "AND t.category_id <> :drafts_category"
      Latest.optional :category_mutes, <<~SQL
        AND (t.category_id IS NULL OR t.category_id <> ALL(:muted_categories) OR tu.notification_level > 1)
      SQL
      Latest.optional :category_mutes_with_watched_tags,
                      category_mutes: <<~SQL
                        AND (t.category_id IS NULL OR t.category_id <> ALL(:muted_categories)
                          OR tu.notification_level > 1 OR EXISTS (
                            SELECT 1 FROM topic_tags tt
                            WHERE tt.topic_id = t.id AND tt.tag_id = ANY(:watched_tags)
                          ))
                      SQL

      Latest.optional :any_muted_tag,
                      tag_mutes: <<~SQL
                        AND (NOT EXISTS (
                          SELECT 1 FROM topic_tags tt WHERE tt.topic_id = t.id AND tt.tag_id = ANY(:muted_tags)
                        ) {viewers_watch_category})
                      SQL
      Latest.optional :all_muted_tags,
                      tag_mutes: <<~SQL
                        AND (NOT EXISTS (SELECT 1 FROM topic_tags tt WHERE tt.topic_id = t.id)
                          OR EXISTS (SELECT 1 FROM topic_tags tt WHERE tt.topic_id = t.id AND tt.tag_id <> ALL(:muted_tags))
                          {viewers_watch_category})
                      SQL
      Latest.optional :first_page,
                      first_page_limit: "- (SELECT count(*) FROM pins)",
                      first_page_pins: "UNION ALL SELECT id, pinned_at, bumped_at, pinned FROM pins"

      # Optional states on one axis are mutually exclusive. Declare the product
      # here so both qsql boot and the standalone schema checker see every plan.
      VARIANTS =
        [nil, :first_page].product(
          [nil, :restricted_categories],
          [nil, :visible_only],
          [nil, :no_definitions],
          [nil, :without_drafts],
          [nil, :category_mutes, :category_mutes_with_watched_tags],
          [nil, :any_muted_tag, :all_muted_tags],
        ).to_h { |parts| [parts.compact.freeze, Latest.variant(*parts.compact)] }.freeze

      TopicUsers = many <<~SQL
        SELECT topic_id, last_read_post_number, last_visited_at, notification_level,
               cleared_pinned_at, bookmarked, liked
        FROM topic_users WHERE user_id = :viewer AND topic_id = ANY(:ids)
      SQL

      Dismissed = column <<~SQL
        SELECT topic_id FROM dismissed_topic_users WHERE user_id = :viewer AND topic_id = ANY(:ids)
      SQL

      FirstPosts = many <<~SQL
        SELECT id, topic_id, user_id, post_number, post_type, hidden, deleted_at, created_at, like_count
        FROM posts WHERE topic_id = ANY(:ids) AND post_number = 1 AND deleted_at IS NULL
      SQL

      NestedTopicIds = column <<~SQL
        SELECT topic_id FROM nested_topics WHERE topic_id = ANY(:ids)
      SQL

      TagNotifications = many <<~SQL
        SELECT tag_id, notification_level FROM tag_users
        WHERE user_id = :viewer AND (notification_level = 0 OR notification_level >= 3)
      SQL

      TopicTags = many <<~SQL
        SELECT tt.topic_id, t.id, t.name, t.slug, t.description, t.staff_topic_count, t.public_topic_count
        FROM topic_tags tt JOIN tags t ON t.id = tt.tag_id
        WHERE tt.topic_id = ANY(:ids)
      SQL
    end
  end
end
