# frozen_string_literal: true

require_relative "latest_queries"

module DiscourseTopicVoting
  module Latest
    def self.load(page)
      return {} if !SiteSetting.topic_voting_enabled || page.ids.empty?

      LatestQueries::VotableTopics.call(
        page.db,
        topic_ids: page.ids,
        viewer_id: page.viewer.id,
        regular_archetype: Archetype.default,
      ).index_by(&:topic_id)
    end

    def self.fields(_page, topic, vote)
      return {} if !SiteSetting.topic_voting_enabled || topic.archetype != Archetype.default
      return { can_vote: false } if vote.nil?

      { vote_count: vote.vote_count, can_vote: true, user_voted: vote.user_voted }
    end
  end
end
