# frozen_string_literal: true

module TopicListData
  module Auth
    def self.find_viewer(id)
      if row = AuthQueries::Viewer.call(TopicListData.db, id:)
        Viewer.new(row)
      end
    end

    # qsql issues these writes on Rails' lease but does not go through the
    # adapter SQL classifier. Honor Rails' logical write-prevention role too.
    def self.write(statement, **binds)
      adapter = ActiveRecord::Base.lease_connection
      raise ActiveRecord::ReadOnlyError, "Write blocked on read-only connection" if adapter.preventing_writes?

      statement.call(TopicListData.db, **binds)
    rescue PG::ReadOnlySqlTransaction => error
      raise ActiveRecord::ReadOnlyError, error.message
    end

    def self.developer_ids
      Developer.id_cache.defer_get_set("ids") do
        AuthQueries::DeveloperIds.call(TopicListData.db).to_set
      end
    end

    class Viewer
      attr_accessor :authenticated_with_oauth, :is_impersonating, :impersonation_expires_at

      def initialize(row)
        @row = row
      end

      delegate :id,
               :username,
               :username_lower,
               :name,
               :active,
               :approved,
               :admin,
               :moderator,
               :staged,
               :trust_level,
               :locale,
               :ip_address,
               :uploaded_avatar_id,
               :created_at,
               :first_seen_at,
               :previous_visit_at,
               to: :@row

      alias_method :admin?, :admin
      alias_method :moderator?, :moderator
      alias_method :staged?, :staged
      alias_method :active?, :active
      alias_method :approved?, :approved

      def staff?
        admin || moderator
      end

      def regular?
        !staff?
      end

      def suspended?
        !!(@row.suspended_till && @row.suspended_till > Time.zone.now)
      end

      def silenced?
        !!(@row.silenced_till && @row.silenced_till > Time.zone.now)
      end

      def anonymous?
        SiteSetting.allow_anonymous_mode && trust_level >= 1 &&
          AuthQueries::IsAnonymous.call(TopicListData.db, id:)
      end

      def is_system_user?
        id == Discourse::SYSTEM_USER_ID
      end

      def human?
        User.human_user_id?(id)
      end

      def bot?
        !human?
      end

      def has_trust_level?(level)
        raise InvalidTrustLevel.new("Invalid trust level #{level}") unless TrustLevel.valid?(level)

        admin? || moderator? || staged? || TrustLevel.compare(trust_level, level)
      end

      def has_trust_level_or_staff?(level)
        return admin? if level.to_s == "admin"
        return staff? if level.to_s == "staff"
        has_trust_level?(level.to_i)
      end

      def guardian
        Guardian.new(self)
      end

      def in_any_groups?(group_ids)
        User.in_any_groups?(self, group_ids)
      end

      def belonging_to_group_ids
        @belonging_to_group_ids ||= Access.group_ids(id)
      end

      def secure_category_ids
        @secure_category_ids ||= Access.secure_category_ids(self)
      end

      def whisperer?
        ids = SiteSetting.whispers_allowed_groups_map
        ids.present? && (admin? || belonging_to_group_ids.intersect?(ids))
      end

      def effective_locale
        if SiteSetting.allow_user_locale && locale.present? && I18n.locale_available?(locale)
          locale
        else
          SiteSetting.default_locale
        end
      end

      def email
        return @email if defined?(@email)

        @email = AuthQueries::Email.call(TopicListData.db, id:)
      end

      def user_option
        return @user_option if defined?(@user_option)

        if row = AuthQueries::Options.call(TopicListData.db, id:)
          @user_option = Options.new(self, row)
        else
          @user_option = nil
        end
      end

      def user_stat
        @user_stat ||= AuthQueries::Stats.call(TopicListData.db, id:)
      end

      def avatar_template
        if is_system_user? && SiteSetting.logo_small && SiteSetting.use_site_small_logo_as_system_avatar
          Discourse.store.cdn_url(SiteSetting.logo_small.url)
        else
          User.avatar_template(username, uploaded_avatar_id)
        end
      end
    end

    class Options
      def initialize(viewer, row)
        @viewer = viewer
        @row = row
      end

      delegate :theme_ids,
               :theme_key_seq,
               :watched_precedence_over_muted,
               :show_original_content,
               :understood_languages,
               to: :@row

      def homepage
        UserOption::HOMEPAGES[@row.homepage_id] ||
          ("hot" if @row.homepage_id == 8 && SiteSetting.top_menu_map.include?("hot"))
      end

      def treat_as_new_topic_start_date
        duration =
          @row.new_topic_duration_minutes || SiteSetting.default_other_new_topic_duration_minutes.to_i
        start =
          case duration
          when User::NewTopicDuration::ALWAYS
            @viewer.created_at
          when User::NewTopicDuration::LAST_VISIT
            @viewer.previous_visit_at || @viewer.user_stat.new_since
          else
            duration.minutes.ago
          end
        [start, @viewer.created_at, Time.at(SiteSetting.min_new_topics_time).to_datetime].max
      end
    end

    # A cookie token has the same provider-facing lifecycle as UserAuthToken;
    # neither the token nor the effective/acting users are Active Record objects.
    class CookieToken
      def initialize(row)
        @row = row
        @auth_token_seen = row.auth_token_seen
      end

      attr_reader :auth_token_seen, :unhashed_auth_token

      delegate :id, :user_id, :auth_token, :authenticated_with_oauth, :rotated_at, to: :@row

      def self.lookup(unhashed_token, info)
        token = UserAuthToken.hash_token(unhashed_token)
        row =
          AuthQueries::Token.call(
            TopicListData.db,
            token:,
            cutoff: SiteSetting.maximum_session_age.hours.ago,
          )
        if !row
          log("miss token", nil, token, info) if SiteSetting.verbose_auth_token_logging
          return
        end

        new(row).tap { |cookie| cookie.record_seen(token, info) }
      end

      def self.log(action, record, token, info)
        Auth.write(
          AuthQueries::TokenLog,
          action:,
          token_id: record&.id,
          user_id: record&.user_id,
          token:,
          user_agent: info&.[](:user_agent),
          client_ip: info&.[](:client_ip)&.to_s,
          path: info&.[](:path),
          now: Time.zone.now,
        )
      end

      def record_seen(token, info)
        if auth_token != token && @row.prev_auth_token == token && auth_token_seen
          changed =
            Auth.write(AuthQueries::MarkUnseen, id:, token:, cutoff: 1.minute.ago)
          # Keep the previous seen state in this request so the client has another
          # chance to receive the current cookie, matching UserAuthToken.lookup.
          action = changed.zero? ? "prev seen token unchanged" : "prev seen token"
        elsif info&.[](:seen) && !auth_token_seen && auth_token == token
          changed = Auth.write(AuthQueries::MarkSeen, id:, token:, now: Time.zone.now)
          @auth_token_seen = true if changed == 1
          action = changed.zero? ? "seen wrong token" : "seen token"
        end
        if action && SiteSetting.verbose_auth_token_logging
          self.class.log(action, self, auth_token, info)
        end
      end

      def user
        return @user if defined?(@user)

        @user = impersonated_user || acting_user
      end

      def acting_user
        return @acting_user if defined?(@acting_user)

        @acting_user = Auth.find_viewer(user_id)
      end

      def rotate!(info)
        token = SecureRandom.hex(16)
        user_agent = info&.[](:user_agent) || @row.user_agent
        client_ip = (info&.[](:client_ip) || @row.client_ip)&.to_s
        row =
          Auth.write(
            AuthQueries::Rotate,
            id:,
            user_agent:,
            client_ip:,
            token: UserAuthToken.hash_token(token),
            now: Time.zone.now,
            safeguard: 30.seconds.ago,
          )
        return false if !row

        @row = row
        @auth_token_seen = row.auth_token_seen
        @unhashed_auth_token = token
        self.class.log("rotate", self, auth_token, user_agent:, client_ip:, path: info&.[](:path))
        true
      end

      private

      def impersonated_user
        id = @row.impersonated_user_id
        expires_at = @row.impersonation_expires_at
        return if id.blank? || expires_at.blank? || expires_at.past?

        puppet = Auth.find_viewer(id)
        return unless Guardian.new(acting_user).can_impersonate?(puppet)

        puppet.tap do |user|
          user.is_impersonating = true
          user.impersonation_expires_at = expires_at
        end
      end
    end
  end
end
