# frozen_string_literal: true

module TopicListData
  class Renderer
    class Posters
      def initialize(page)
        @page = page
        @sideloads = {}
        @users = {}
        @primary_groups = {}
        @flair_groups = {}
      end

      attr_reader :sideloads

      def for_topic(topic)
        original = topic.user_id
        latest = topic.last_post_user_id
        featured = [
          topic.featured_user1_id,
          topic.featured_user2_id,
          topic.featured_user3_id,
          topic.featured_user4_id,
        ]
        extra = Array(@page.poster_user_ids(topic))
        ids = [original, *extra, latest, *featured.compact.uniq]
        users = ids.uniq.filter_map { |id| @page.users[id] }.take(5)
        if latest != original && !extra.include?(latest)
          users.reject! { |user| user.id == latest }
          users << @page.users[latest] if @page.users[latest]
        end

        roles = Hash.new { |hash, id| hash[id] = [] }
        translations = (@translations ||= TopicPostersSummary.translations)
        roles[original] << translations[:original_poster]
        roles[latest] << translations[:most_recent_poster]
        recent = featured.last(TopicFeaturedUsers.recent_poster_count)
        featured.compact.uniq.each do |id|
          roles[id] << translations[recent.include?(id) ? :recent_poster : :frequent_poster]
        end
        extra.each { |id| roles[id] << (@extra_role ||= I18n.t(:accepted_answer)) }
        [users, roles, ids.uniq.size == 1]
      end

      def render(users, roles, latest, single_poster)
        users.map do |user|
          primary_group = @page.groups[user.primary_group_id]
          flair_group = @page.groups[user.flair_group_id]
          sideload(user, primary_group, flair_group)
          extras = single_poster ? "latest single" : "latest" if latest == user.id
          {
            extras:,
            description: roles[user.id].join(@translations[:joiner]),
            user_id: user.id,
            primary_group_id: primary_group&.id,
            flair_group_id: flair_group&.id,
          }
        end
      end

      private

      def sideload(user, primary_group, flair_group)
        @sideloads[:users] ||= []
        @sideloads[:primary_groups] ||= []
        @sideloads[:flair_groups] ||= []

        unless @users[user.id]
          @sideloads[:users] << user_fields(user, primary_group, flair_group)
          @users[user.id] = true
        end
        if primary_group && !@primary_groups[primary_group.id]
          @sideloads[:primary_groups] << { id: primary_group.id, name: primary_group.name }
          @primary_groups[primary_group.id] = true
        end
        if flair_group && !@flair_groups[flair_group.id]
          @sideloads[:flair_groups] << flair_fields(flair_group)
          @flair_groups[flair_group.id] = true
        end
      end

      def user_fields(user, primary_group, flair_group)
        fields = { id: user.id, username: user.username }
        fields[:name] = user.name if SiteSetting.enable_names?
        fields[:avatar_template] = avatar_template(user)
        fields[:flair_name] = flair_group.name if flair_group
        fields[:flair_url] = flair_url(flair_group) if flair_group &&
          flair_url(flair_group).present?
        fields[:flair_bg_color] = flair_group.flair_bg_color if flair_group&.flair_bg_color.present?
        fields[:flair_color] = flair_group.flair_color if flair_group&.flair_color.present?
        fields[:flair_group_id] = user.flair_group_id if user.flair_group_id.present?
        fields[:primary_group_name] = primary_group.name if primary_group
        fields[:admin] = true if user.admin
        fields[:moderator] = true if user.moderator
        fields[:trust_level] = user.trust_level
        fields
      end

      def avatar_template(user)
        if user.id == Discourse::SYSTEM_USER_ID && SiteSetting.use_site_small_logo_as_system_avatar
          logo = @page.uploads[SiteSetting.current[:logo_small].to_i]
          return Discourse.store.cdn_url(logo.url) if logo
        end
        User.avatar_template(user.username, user.uploaded_avatar_id)
      end

      def flair_fields(group)
        {
          id: group.id,
          name: group.name,
          flair_url: flair_url(group),
          flair_bg_color: group.flair_bg_color,
          flair_color: group.flair_color,
        }
      end

      def flair_url(group)
        return group.flair_icon if group.flair_icon.present?
        if (upload = @page.uploads[group.flair_upload_id])
          GlobalPath.upload_cdn_path(upload.url)
        end
      end
    end
  end
end
