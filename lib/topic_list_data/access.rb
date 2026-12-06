# frozen_string_literal: true

module TopicListData
  module Access
    # If false, callers must still filter by the actual set of allowed category IDs.
    def self.all_categories_allowed?(guardian)
      guardian.is_admin? && !SiteSetting.suppress_secured_categories_from_admin
    end

    def self.group_ids(user_id)
      AccessQueries::GroupIds.call(TopicListData.db, user_id:)
    end

    def self.public_category_ids
      AccessQueries::PublicCategoryIds.call(TopicListData.db)
    end

    def self.secure_category_ids(viewer)
      if all_categories_allowed?(viewer.guardian)
        AccessQueries::AdminSecureCategoryIds.call(TopicListData.db)
      else
        AccessQueries::SecureCategoryIds.call(
          TopicListData.db,
          user_id: viewer.id,
          logged_in: Group::AUTO_GROUPS[:logged_in_users],
        )
      end
    end

    def self.can_create_topic_in_any_category?(guardian)
      binds = {
        user_id: guardian.user.id,
        full: CategoryGroup.permission_types[:full],
        everyone: Group::AUTO_GROUPS[:everyone],
        logged_in: Group::AUTO_GROUPS[:logged_in_users],
      }
      statement =
        if SiteSetting.allow_uncategorized_topics
          guardian.is_staged? ? AccessQueries::CanCreateTopicStaged : AccessQueries::CanCreateTopic
        else
          binds[:uncategorized] = SiteSetting.uncategorized_category_id
          if guardian.is_staged?
            AccessQueries::CanCreateTopicStagedUncategorizedRestricted
          else
            AccessQueries::CanCreateTopicUncategorizedRestricted
          end
        end
      statement.call(TopicListData.db, **binds)
    end

    def self.moderated_category_ids(user_id)
      AccessQueries::ModeratedCategoryIds.call(TopicListData.db, user_id:).to_set
    end
  end
end
