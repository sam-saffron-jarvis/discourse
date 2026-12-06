# frozen_string_literal: true

module DiscourseTopicVoting
  module Latest
    def self.queue(page, pipeline)
      return if !SiteSetting.topic_voting_enabled

      pipeline.call(
        LatestQueries::VotableTopics,
        topic_ids: page.ids,
        viewer_id: page.viewer.id,
        regular_archetype: Archetype.default,
      )
    end

    def self.load(_page, votes)
      votes.value
    end

    def self.fields(_page, topic, vote)
      return {} if !SiteSetting.topic_voting_enabled || topic.archetype != Archetype.default
      return { can_vote: false } if vote.nil?

      { vote_count: vote.vote_count, can_vote: true, user_voted: vote.user_voted }
    end
  end
end
