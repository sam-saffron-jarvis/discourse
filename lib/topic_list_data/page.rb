# frozen_string_literal: true

module TopicListData
  class Page
    EMPTY_HASH = {}.freeze
    EMPTY_LIST = [].freeze

    attr_reader :db,
                :viewer,
                :guardian,
                :options,
                :per_page,
                :more_topics_url,
                :topics,
                :ids,
                :topic_users,
                :category_users,
                :categories,
                :dismissed_topic_ids,
                :first_posts,
                :tags_by_topic,
                :users,
                :groups,
                :uploads,
                :thumbnails_by_upload,
                :optimized_images,
                :nested_topic_ids

    def self.supports?(viewer, options)
      viewer && options.all? { |key, value| value.nil? || key == :page || key == :no_definitions }
    end

    def self.load(viewer:, guardian:, options:, more_topics_url:)
      new(TopicListData.db, viewer, guardian, options, more_topics_url).load
    end

    def initialize(db, viewer, guardian, options, more_topics_url)
      @db = db
      @viewer = viewer
      @guardian = guardian
      @options = options
      @per_page = TopicQuery::DEFAULT_PER_PAGE_COUNT
      @more_topics_url = more_topics_url
    end

    def load
      @topics = Topics.load(db, viewer, guardian, options, per_page)
      @ids = topics.map(&:id)
      category_ids = topics.filter_map(&:category_id).uniq
      @topic_users = rows(TopicsQueries::TopicUsers, ids, viewer: viewer.id).index_by(&:topic_id)
      @dismissed_topic_ids = rows(TopicsQueries::Dismissed, ids, viewer: viewer.id).to_set
      @first_posts = rows(TopicsQueries::FirstPosts, ids).index_by(&:topic_id)
      ids.each { |id| @first_posts[id] = nil unless @first_posts.key?(id) }
      @categories = rows(CategoriesQueries::PageCategories, category_ids).index_by(&:id)
      @category_users = load_category_users(category_ids)
      @tags_by_topic =
        (
          if SiteSetting.tagging_enabled
            rows(TopicsQueries::TopicTags, ids).group_by(&:topic_id)
          else
            EMPTY_HASH
          end
        )
      @nested_topic_ids =
        (
          if SiteSetting.nested_replies_enabled
            rows(TopicsQueries::NestedTopicIds, ids).to_set
          else
            EMPTY_LIST
          end
        )
      @extensions = load_extensions
      load_posters
      load_media
      self
    end

    def category = nil # This source represents the global, not category-specific, list.
    def nested_topic?(topic) = nested_topic_ids.include?(topic.id)
    def translated_topic?(_topic) = false # Localized lists are not supported by this source.
    def group_ids = viewer.belonging_to_group_ids
    def theme_modifiers = guardian.topic_list_theme_modifiers

    def plugin_fields(topic)
      @extensions.each_with_object({}) do |(extension, by_topic), fields|
        extension
          .loader
          .fields(self, topic, by_topic[topic.id])
          .each_pair do |key, value|
            if extension.fields.include?(key)
              fields[key] = value
            else
              TopicListData.reject_undeclared_field!(extension.name, key)
            end
          end
      end
    end

    def poster_user_ids(topic)
      @extensions.flat_map do |extension, by_topic|
        if extension.loader.respond_to?(:poster_user_ids)
          extension.loader.poster_user_ids(by_topic[topic.id]) || EMPTY_LIST
        else
          EMPTY_LIST
        end
      end
    end

    private

    def load_extensions
      return EMPTY_LIST if ids.empty?

      TopicListData.extensions.values.filter_map do |extension|
        attachments = extension.loader.load(self)
        [extension, attachments] if attachments
      end
    end

    def load_category_users(category_ids)
      rows(CategoriesQueries::CategoryUsers, category_ids, viewer: viewer.id).index_by(
        &:category_id
      )
    end

    def load_posters
      user_ids =
        topics.flat_map do |topic|
          [
            topic.user_id,
            topic.last_post_user_id,
            topic.featured_user1_id,
            topic.featured_user2_id,
            topic.featured_user3_id,
            topic.featured_user4_id,
            *poster_user_ids(topic),
          ]
        end
      @users = rows(UsersQueries::Posters, user_ids.compact.uniq).index_by(&:id)
      group_ids =
        users.values.flat_map { |user| [user.primary_group_id, user.flair_group_id] }.compact.uniq
      @groups = rows(UsersQueries::PosterGroups, group_ids).index_by(&:id)
    end

    def load_media
      topic_upload_ids = topics.filter_map(&:image_upload_id).uniq
      upload_ids = topic_upload_ids + groups.values.filter_map(&:flair_upload_id)
      if users.key?(Discourse::SYSTEM_USER_ID) && SiteSetting.use_site_small_logo_as_system_avatar
        logo_id = SiteSetting.current[:logo_small].to_i
        upload_ids << logo_id if logo_id != Upload::SEEDED_ID_THRESHOLD
      end
      upload_ids.uniq!
      @uploads = rows(MediaQueries::Uploads, upload_ids).index_by(&:id)
      @thumbnails_by_upload = rows(MediaQueries::Thumbnails, topic_upload_ids).group_by(&:upload_id)
      optimized_ids = thumbnails_by_upload.values.flatten.filter_map(&:optimized_image_id).uniq
      @optimized_images = rows(MediaQueries::OptimizedImages, optimized_ids).index_by(&:id)
    end

    def rows(statement, ids, **binds)
      ids.empty? ? EMPTY_LIST : statement.call(db, ids:, **binds)
    end
  end
end
