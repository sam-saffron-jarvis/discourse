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
                :category_ids,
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
      @category_ids = topics.filter_map(&:category_id).uniq
      @topic_upload_ids = topics.filter_map(&:image_upload_id).uniq
      load_page_rows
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

    def load_page_rows
      core, extensions =
        db.pipeline do |pipeline|
          [
            queue_page_rows(pipeline),
            (
              if ids.empty?
                EMPTY_LIST
              else
                TopicListData.extensions.values.map do |extension|
                  loader = extension.loader
                  [extension, (loader.queue(self, pipeline) if loader.respond_to?(:queue))]
                end
              end
            ),
          ]
        end
      @topic_users = core.fetch(:topic_users).value
      @dismissed_topic_ids = core[:dismissed]&.value&.to_set || EMPTY_LIST
      @first_posts = core.fetch(:first_posts).value
      ids.each { |id| @first_posts[id] = nil unless @first_posts.key?(id) }
      @categories = core.fetch(:categories).value
      @category_users = core.fetch(:category_users).value
      @tags_by_topic = core[:tags]&.value || EMPTY_HASH
      @nested_topic_ids = core[:nested]&.value&.to_set || EMPTY_LIST
      @thumbnails_by_upload = core.fetch(:thumbnails).value
      @extensions =
        extensions.filter_map do |extension, queued|
          attachments =
            if queued
              extension.loader.load(self, queued)
            elsif !extension.loader.respond_to?(:queue)
              EMPTY_HASH
            end
          [extension, attachments] if attachments
        end
    end

    def queue_page_rows(pipeline)
      {
        topic_users: pipeline.call(TopicsQueries::TopicUsers, ids:, viewer: viewer.id),
        dismissed:
          (pipeline.call(TopicsQueries::Dismissed, ids:, viewer: viewer.id) unless ids.empty?),
        first_posts: pipeline.call(TopicsQueries::FirstPosts, ids:),
        categories: pipeline.call(CategoriesQueries::PageCategories, ids: category_ids),
        category_users:
          pipeline.call(CategoriesQueries::CategoryUsers, ids: category_ids, viewer: viewer.id),
        tags: (pipeline.call(TopicsQueries::TopicTags, ids:) if SiteSetting.tagging_enabled),
        nested:
          (
            if SiteSetting.nested_replies_enabled && !ids.empty?
              pipeline.call(TopicsQueries::NestedTopicIds, ids:)
            end
          ),
        thumbnails: pipeline.call(MediaQueries::Thumbnails, ids: @topic_upload_ids),
      }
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
      @users = UsersQueries::Posters.call(db, ids: user_ids.compact.uniq)
      group_ids =
        users.values.flat_map { |user| [user.primary_group_id, user.flair_group_id] }.compact.uniq
      @groups = UsersQueries::PosterGroups.call(db, ids: group_ids)
    end

    def load_media
      upload_ids = @topic_upload_ids + groups.values.filter_map(&:flair_upload_id)
      if users.key?(Discourse::SYSTEM_USER_ID) && SiteSetting.use_site_small_logo_as_system_avatar
        logo_id = SiteSetting.current[:logo_small].to_i
        upload_ids << logo_id if logo_id != Upload::SEEDED_ID_THRESHOLD
      end
      optimized_ids = thumbnails_by_upload.values.flatten.filter_map(&:optimized_image_id).uniq
      uploads, optimized_images =
        db.pipeline do |pipeline|
          [
            pipeline.call(MediaQueries::Uploads, ids: upload_ids.uniq),
            pipeline.call(MediaQueries::OptimizedImages, ids: optimized_ids),
          ]
        end
      @uploads = uploads.value
      @optimized_images = optimized_images.value
    end
  end
end
