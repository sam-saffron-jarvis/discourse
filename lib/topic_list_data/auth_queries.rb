# frozen_string_literal: true

module TopicListData
  module AuthQueries
    if defined?(Qsql)
      extend Qsql::Queries

      fragment :token_columns, <<~SQL
        id, user_id, auth_token, prev_auth_token, auth_token_seen,
        authenticated_with_oauth, host(client_ip) AS client_ip, user_agent, rotated_at,
        impersonated_user_id, impersonation_expires_at
      SQL

      Token = one <<~SQL
        SELECT {token_columns}
        FROM user_auth_tokens
        WHERE rotated_at > :cutoff AND (auth_token = :token OR prev_auth_token = :token)
        ORDER BY id
        LIMIT 1
      SQL

      Viewer = one <<~SQL
        SELECT id, username, username_lower, name, active, approved, admin, moderator, staged,
               trust_level, locale, suspended_till, silenced_till, uploaded_avatar_id,
               created_at, first_seen_at, previous_visit_at, host(ip_address) AS ip_address
        FROM users
        WHERE id = :id
      SQL

      Options = one <<~SQL
        SELECT theme_ids, theme_key_seq, homepage_id, new_topic_duration_minutes,
               watched_precedence_over_muted, show_original_content, understood_languages
        FROM user_options
        WHERE user_id = :id
      SQL

      Stats = one <<~SQL
        SELECT first_unread_at, new_since
        FROM user_stats
        WHERE user_id = :id
      SQL

      Email = value <<~SQL
        SELECT email FROM user_emails WHERE user_id = :id AND "primary"
        LIMIT 1
      SQL

      IsAnonymous = value <<~SQL
        SELECT EXISTS (SELECT 1 FROM anonymous_users WHERE user_id = :id) AS anonymous
      SQL

      DeveloperIds = column "SELECT user_id FROM developers"

      MarkUnseen = exec <<~SQL
        UPDATE user_auth_tokens SET auth_token_seen = FALSE
        WHERE id = :id AND prev_auth_token = :token AND rotated_at < :cutoff
      SQL

      MarkSeen = exec <<~SQL
        UPDATE user_auth_tokens SET auth_token_seen = TRUE, seen_at = :now
        WHERE id = :id AND auth_token = :token
      SQL

      Rotate = one <<~SQL
        UPDATE user_auth_tokens
        SET auth_token_seen = FALSE, seen_at = NULL,
            user_agent = :user_agent, client_ip = :client_ip,
            prev_auth_token = CASE WHEN auth_token_seen THEN auth_token ELSE prev_auth_token END,
            auth_token = :token, rotated_at = :now
        WHERE id = :id AND (auth_token_seen OR rotated_at < :safeguard)
        RETURNING {token_columns}
      SQL

      TokenLog = exec <<~SQL
        INSERT INTO user_auth_token_logs
          (action, user_auth_token_id, user_id, auth_token, user_agent, client_ip, path, created_at)
        VALUES (:action, :token_id, :user_id, :token, :user_agent, :client_ip, :path, :now)
      SQL
    end
  end
end
