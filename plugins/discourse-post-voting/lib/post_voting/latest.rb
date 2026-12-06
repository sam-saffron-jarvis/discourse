# frozen_string_literal: true

module PostVoting
  module Latest
    def self.load(_page)
      {}
    end

    def self.fields(page, topic, _attachment)
      if SiteSetting.post_voting_enabled && topic.subtype == Topic::POST_VOTING_SUBTYPE &&
           (!SiteSetting.nested_replies_enabled || !page.nested_topic?(topic))
        { is_post_voting: true }
      else
        {}
      end
    end
  end
end
