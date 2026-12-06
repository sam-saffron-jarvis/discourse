# frozen_string_literal: true

module TopicListData
  module Topics
    def self.load(db, viewer, guardian, options, per_page)
      statement, binds = statement_and_binds(db, viewer, guardian, options, per_page)
      statement.call(db, **binds)
    end

    def self.statement_and_binds(db, viewer, guardian, options, per_page)
      page = options[:page].to_i
      parts = []
      parts << :first_page if page.zero?
      binds = { viewer: viewer.id, per_page:, page_offset: page * per_page }

      unless Access.all_categories_allowed?(guardian)
        parts << :restricted_categories
        binds[:allowed_categories] = guardian.allowed_category_ids
      end
      parts << :visible_only if viewer.regular? && !guardian.can_see_unlisted_topics?
      parts << :no_definitions if options[:no_definitions]
      if SiteSetting.shared_drafts_category.present?
        parts << :without_drafts
        binds[:drafts_category] = SiteSetting.shared_drafts_category.to_i
      end

      levels = NotificationLevels.all
      default_level = CategoryUser.default_notification_level
      query =
        (
          if SiteSetting.max_category_nesting == 3
            CategoriesQueries::ThreeLevelNotifications
          else
            CategoriesQueries::Notifications
          end
        )
      category_levels = query.call(db, viewer: viewer.id, default_level:)
      muted_categories =
        category_levels.filter_map do |row|
          if row.effective_level == levels[:muted] ||
               (row.notification_level.nil? && default_level == levels[:muted])
            row.category_id
          end
        end
      watch_precedence = viewer.user_option.watched_precedence_over_muted
      filter_muted_tags =
        SiteSetting.tagging_enabled && SiteSetting.remove_muted_tags_from_latest != "never"
      tag_levels =
        if filter_muted_tags || (watch_precedence && muted_categories.present?)
          TopicsQueries::TagNotifications.call(db, viewer: viewer.id)
        else
          []
        end

      if muted_categories.present?
        binds[:muted_categories] = muted_categories
        watched =
          tag_levels.filter_map do |row|
            row.tag_id if row.notification_level >= levels[:watching]
          end if watch_precedence
        if watched.present?
          parts << :category_mutes_with_watched_tags
          binds[:watched_tags] = watched
        else
          parts << :category_mutes
        end
      end
      if filter_muted_tags
        muted_tags =
          tag_levels.filter_map { |row| row.tag_id if row.notification_level == levels[:muted] }
        if muted_tags.present?
          parts << (
            SiteSetting.remove_muted_tags_from_latest == "always" ? :any_muted_tag : :all_muted_tags
          )
          binds[:muted_tags] = muted_tags
          binds[:watched_categories] = (
            if watch_precedence
              category_levels.filter_map do |row|
                if row.notification_level && row.notification_level >= levels[:watching]
                  row.category_id
                end
              end
            else
              []
            end
          )
        end
      end
      [TopicsQueries::Latest.variant(*parts), binds]
    end
  end
end
