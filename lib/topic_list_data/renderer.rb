# frozen_string_literal: true

module TopicListData
  # Wire format for authenticated global Latest. Keep the attribute order in sync
  # with TopicListSerializer and TopicListItemSerializer; nil and omission differ.
  class Renderer
    # Reserved even when a core attribute or association is omitted by Latest.
    CORE_TOPIC_FIELDS = %i[
      id
      title
      fancy_title
      slug
      posts_count
      reply_count
      highest_post_number
      image_url
      created_at
      last_posted_at
      bumped
      bumped_at
      archetype
      unseen
      last_read_post_number
      unread
      new_posts
      unread_posts
      pinned
      unpinned
      excerpt
      visible
      closed
      archived
      is_warning
      notification_level
      bookmarked
      liked
      unicode_title
      unread_by_group_member
      thumbnails
      visibility_reason_id
      last_poster
      tags
      tags_descriptions
      views
      like_count
      has_summary
      last_poster_username
      category_id
      op_like_count
      op_can_like
      op_liked
      first_post_id
      pinned_globally
      liked_post_numbers
      featured_link
      featured_link_root_domain
      allowed_user_count
      participant_groups
      is_hot
      is_nested_view
      has_new_replies
      posters
      participants
    ].freeze

    def self.dump(page)
      MultiJson.dump(new(page).as_json)
    end

    def initialize(page)
      @page = page
      @guardian = page.guardian
      @viewer = page.viewer
      @posters = Posters.new(page)
    end

    def as_json
      list = { can_create_topic: @guardian.can_create?(Topic), filter: :latest }
      topics = @page.topics
      per_page = @page.per_page
      if @page.more_topics_url.present? && topics.size == per_page
        list[:more_topics_url] = @page.more_topics_url
      end
      list[:per_page] = per_page
      list[:top_tags] = Tag.top_tags(guardian: @guardian) if Tag.include_tags?
      list[:topics] = topics.map { |topic| render_topic(topic) }
      list[:categories] = categories(topics) if @guardian.can_lazy_load_categories?

      # The association sideloads precede the root in the original response.
      @posters.sideloads.merge!(topic_list: list)
    end

    private

    def render_topic(topic)
      topic_user = @page.topic_users[topic.id]
      pinned = PinnedCheck.pinned?(topic, topic_user)
      poster_users, poster_roles, single_poster = @posters.for_topic(topic)

      fields = {}
      fancy_title =
        if SiteSetting.title_fancy_entities?
          topic.fancy_title || Topic.fancy_title(topic.title)
        else
          ERB::Util.html_escape(topic.title)
        end
      fields[:fancy_title] = fancy_title if fancy_title.present?
      fields[:id] = topic.id
      fields[:title] = topic.title
      fields[:slug] = topic.slug || (topic.title.blank? ? "" : Slug.for(topic.title))
      fields[:posts_count] = topic.posts_count
      fields[:reply_count] = topic.reply_count
      fields[:highest_post_number] = highest_post_number(topic)
      fields[:image_url] = images.image_url(topic)
      fields[:created_at] = topic.created_at
      fields[:last_posted_at] = topic.last_posted_at
      fields[:bumped] = topic.created_at < topic.bumped_at
      fields[:bumped_at] = topic.bumped_at
      fields[:archetype] = topic.archetype
      fields[:unseen] = unseen?(topic, topic_user)
      if topic_user
        unread = Unread.new(topic, topic_user, @guardian).unread_posts
        fields[:last_read_post_number] = topic_user.last_read_post_number
        fields[:unread] = 0
        fields[:new_posts] = unread
        fields[:unread_posts] = unread
      end
      fields[:pinned] = pinned
      fields[:unpinned] = PinnedCheck.unpinned?(topic, topic_user)
      fields[:excerpt] = topic.excerpt if pinned || include_excerpts?
      fields[:visible] = topic.visible
      fields[:closed] = topic.closed
      fields[:archived] = topic.archived
      fields[:is_warning] = true if topic.subtype == TopicSubtype.moderator_warning
      fields[:notification_level] = topic_user.notification_level if topic_user
      fields[:bookmarked] = topic_user&.bookmarked
      fields[:liked] = topic_user&.liked
      if topic.title.match?(/:[\w\-+]+:/)
        fields[:unicode_title] = Emoji.gsub_emoji_to_unicode(topic.title)
      end
      fields[:thumbnails] = images.thumbnails(topic) if images.include_thumbnails?
      if topic.visibility_reason_id.present?
        fields[:visibility_reason_id] = topic.visibility_reason_id
      end

      append_tags(fields, topic) if @guardian.can_see_tags?(topic)
      fields[:views] = topic.views
      fields[:like_count] = topic.like_count
      fields[:has_summary] = topic.has_summary
      fields[:last_poster_username] = poster_users
        .find { |user| user.id == topic.last_post_user_id }
        &.username
      fields[:category_id] = topic.category_id
      fields[:op_like_count] = @page.first_posts[topic.id]&.like_count
      fields[:pinned_globally] = topic.pinned_globally
      if SiteSetting.topic_featured_link_enabled
        link = topic.featured_link
        fields[:featured_link] = link
        fields[:featured_link_root_domain] = MiniSuffix.domain(
          UrlHelper.encode_and_parse(link).hostname,
        ) if link.present?
      end
      fields[:is_hot] = hot_topic_ids.include?(topic.id) if include_hot?

      # Latest never opts into the embedded last_poster association.
      plugin_fields = @page.plugin_fields(topic)
      TopicListData.ordered_plugin_fields.each do |name|
        fields[name] = plugin_fields[name] if plugin_fields.key?(name)
      end
      fields[:posters] = @posters.render(
        poster_users,
        poster_roles,
        topic.last_post_user_id,
        single_poster,
      )
      fields
    end

    def highest_post_number(topic)
      (whisperer? && topic.highest_staff_post_number) || topic.highest_post_number
    end

    def whisperer?
      return @whisperer if defined?(@whisperer)
      @whisperer = @guardian.is_whisperer?
    end

    def unseen?(topic, topic_user)
      return false unless topic_user&.last_read_post_number.nil?
      return false if @page.dismissed_topic_ids.include?(topic.id)
      @new_topic_start ||= @viewer.user_option.treat_as_new_topic_start_date
      topic.created_at >= @new_topic_start
    end

    def include_excerpts?
      return @include_excerpts if defined?(@include_excerpts)
      @include_excerpts =
        SiteSetting.always_include_topic_excerpts || theme_modifiers.serialize_topic_excerpts
    end

    def include_hot?
      return @include_hot if defined?(@include_hot)
      theme_enabled = theme_modifiers.serialize_topic_is_hot
      plugin_enabled = DiscoursePluginRegistry.apply_modifier(:serialize_topic_is_hot, false)
      @include_hot = theme_enabled || plugin_enabled
    end

    def hot_topic_ids
      @hot_topic_ids ||= TopicHotScore.hottest_topic_ids
    end

    def append_tags(fields, topic)
      tags = @page.tags_by_topic.fetch(topic.id, [])
      if !tags.empty? && !@guardian.is_admin?
        visible_ids = @guardian.visible_tag_ids
        tags = tags.select { |tag| visible_ids.include?(tag.id) }
      end
      tags =
        if SiteSetting.tags_sort_alphabetically
          tags.sort_by(&:name)
        else
          count_column = Tag.topic_count_column(@guardian)
          tags.sort_by { |tag| tag.public_send(count_column) }.reverse!
        end
      descriptions = {}
      fields[:tags] = tags.map do |tag|
        descriptions[tag.name] = tag.description&.truncate(TopicTagsMixin::DESCRIPTION_LIMIT)
        { id: tag.id, name: tag.name, slug: tag.slug.presence || "#{tag.id}-tag" }
      end
      descriptions.compact!
      fields[:tags_descriptions] = descriptions
    end

    def categories(topics)
      seen = {}
      topics.each do |topic|
        category = @page.categories[topic.category_id]
        next unless category
        if (parent = @page.categories[category.parent_category_id])
          seen[parent.id] ||= category_badge(parent)
        end
        seen[category.id] ||= category_badge(category)
      end
      seen.values
    end

    def category_badge(category)
      id = category.id
      fields = {
        id:,
        name:
          (
            if id == SiteSetting.uncategorized_category_id
              I18n.t("uncategorized_category_name")
            else
              category.name
            end
          ),
        slug: category.slug,
        color: category.color,
        text_color: category.text_color,
        style_type: Category.style_types.key(category.style_type),
        icon: category.icon,
        emoji: category.emoji,
        read_restricted: category.read_restricted,
      }
      fields[
        :parent_category_id
      ] = category.parent_category_id if category.parent_category_id.present?
      fields
    end

    def images
      @images ||= Images.new(@page, theme_modifiers)
    end

    def theme_modifiers
      @theme_modifiers ||=
        if @page.respond_to?(:theme_modifiers)
          @page.theme_modifiers
        else
          ThemeModifierHelper.new(request: @guardian.request)
        end
    end
  end
end
