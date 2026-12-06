# frozen_string_literal: true

module TopicListData
  # ThemeResolver still owns preview, cookie sequence, and default-theme priority.
  # On cache misses these readers fill the existing Theme cache without AR rows.
  class AuthTheme
    def self.theme_ids
      Theme.get_set_cache("theme_ids") { AuthThemeQueries::ThemeIds.call(TopicListData.db) }
    end

    def self.parent_theme_ids
      Theme.get_set_cache("parent_theme_ids") do
        AuthThemeQueries::ParentThemeIds.call(TopicListData.db)
      end
    end

    def self.user_theme_ids
      Theme.get_set_cache("user_theme_ids") do
        AuthThemeQueries::UserThemeIds.call(TopicListData.db, default_id: SiteSetting.default_theme_id)
      end
    end

    def self.components_for(id)
      Theme.get_set_cache("theme_components_for_#{id}") do
        AuthThemeQueries::ThemeComponents.call(TopicListData.db, parent_id: id)
      end
    end

    def self.allowed_remote_theme_ids
      return if GlobalSetting.allowed_theme_repos.blank?

      Theme.get_set_cache("allowed_remote_theme_ids") do
        urls = GlobalSetting.allowed_theme_repos.split(",").map(&:strip)
        AuthThemeQueries::AllowedRemoteThemeIds.call(TopicListData.db, urls:)
      end
    end

    def self.transform_ids(id)
      return [] if id.blank?

      id = id.to_i
      Theme.get_set_cache("transformed_ids_#{id}") do
        ids = parent_theme_ids.include?(id) ? [id, *components_for(id).sort.uniq] : [id]
        disabled =
          AuthThemeQueries::ThemeAvailability.call(TopicListData.db, ids:).filter_map do |row|
            row.id unless row.enabled && supported?(row)
          end
        ids - disabled
      end
    end

    def self.supported?(row)
      version = Discourse::VERSION::STRING
      min = row.minimum_discourse_version
      max = row.maximum_discourse_version
      (!min || Discourse.has_needed_version?(version, min)) &&
        (!max || Discourse.has_needed_version?(max, version))
    end
    private_class_method :supported?

    def initialize(request:)
      @theme_ids = self.class.transform_ids(request&.env&.[](:resolved_theme_id))
    end

    def topic_thumbnail_sizes
      return [] if @theme_ids.empty?

      @topic_thumbnail_sizes ||= cached_modifier(:topic_thumbnail_sizes) do
        AuthThemeQueries::ThumbnailSizes.call(TopicListData.db, ids: @theme_ids).flat_map do |sizes|
          sizes.filter_map do |dimension|
            parts = dimension.split("x")
            parts.map(&:to_i) if parts.length == 2
          end
        end
      end
    end

    def serialize_topic_excerpts
      boolean_modifier(:serialize_topic_excerpts, AuthThemeQueries::SerializeExcerpts)
    end

    def serialize_topic_op_likes_data
      boolean_modifier(:serialize_topic_op_likes_data, AuthThemeQueries::SerializeOpLikesData)
    end

    def serialize_topic_is_hot
      boolean_modifier(:serialize_topic_is_hot, AuthThemeQueries::SerializeIsHot)
    end

    private

    def boolean_modifier(name, statement)
      return false if @theme_ids.empty?

      @boolean_modifiers ||= {}
      @boolean_modifiers.fetch(name) do
        @boolean_modifiers[name] = cached_modifier(name) do
          statement.call(TopicListData.db, ids: @theme_ids)
        end
      end
    end

    def cached_modifier(name, &block)
      Theme.get_set_cache("#{@theme_ids.join(",")}:modifier:#{name}:#{Theme.compiler_version}", &block)
    end
  end
end
