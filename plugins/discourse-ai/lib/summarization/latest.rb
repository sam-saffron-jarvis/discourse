# frozen_string_literal: true

require_relative "latest_queries"

module DiscourseAi
  module Summarization
    module Latest
      NO_GIST = { ai_topic_gist: nil }.freeze

      def self.load(page)
        if !SiteSetting.discourse_ai_enabled || !SiteSetting.ai_summarization_enabled ||
             !SiteSetting.ai_summary_gists_enabled || page.ids.empty?
          return {}
        end

        agent_id = SiteSetting.ai_summary_gists_agent
        return {} if agent_id.blank?

        rows =
          LatestQueries::Gists.call(
            page.db,
            topic_ids: page.ids,
            agent_id:,
            group_ids: gist_group_ids(page),
          )
        return {} if rows.empty?

        # The LEFT JOIN distinguishes viewers who cannot see the field from
        # viewers who can see it but have no gist to display on this page.
        gists = rows.group_by(&:first)
        translated_topics = SiteSetting.content_localization_enabled
        page.topics.to_h do |topic|
          summaries = gists[topic.id]
          next topic.id, NO_GIST if summaries.nil?

          translated = translated_topics && page.translated_topic?(topic)
          locale = Summarization.display_locale_for(topic.locale, translated:)
          gist =
            locale &&
              summaries.find { |_, candidate, _| LocaleNormalizer.is_same?(candidate, locale) }
          [topic.id, gist ? { ai_topic_gist: gist.last } : NO_GIST]
        end
      end

      def self.fields(_page, _topic, attachment)
        attachment || {}
      end

      def self.gist_group_ids(page)
        auto_groups = Group::AUTO_GROUPS
        ids = page.group_ids.to_a + [auto_groups.fetch(:logged_in_users)]
        # AiAgent maps stored everyone to logged-in users when granular groups
        # are enabled. Both forms therefore authorize this authenticated viewer.
        ids << auto_groups.fetch(:everyone)
        if page.viewer.id == Discourse::SYSTEM_USER_ID
          ids.concat(Group.auto_groups_between(:admins, :trust_level_4))
        end
        ids
      end
      private_class_method :gist_group_ids
    end
  end
end
