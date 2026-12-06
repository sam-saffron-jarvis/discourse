# frozen_string_literal: true

require_relative "latest_queries"

module DiscourseSolved
  module Latest
    Attachment = Struct.new(:answer_author_ids, :can_have_answer, keyword_init: true)

    def self.load(page)
      return {} if !SiteSetting.solved_enabled || page.ids.empty?

      by_topic = {}
      LatestQueries::AnswerAuthors
        .call(page.db, topic_ids: page.ids)
        .each do |topic_id, user_id|
          authors = (by_topic[topic_id] ||= Attachment.new(answer_author_ids: [])).answer_author_ids
          authors << user_id if user_id
        end

      category_ids = page.topics.filter_map(&:category_id).uniq
      return by_topic if category_ids.empty?

      category_fields =
        LatestQueries::CategoryFields
          .call(
            page.db,
            category_ids:,
            empty_box: EMPTY_BOX_ON_UNSOLVED_CUSTOM_FIELD,
            enable_answers: ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD,
          )
          .to_h { |id, show_empty_box, enable_answers| [id, [show_empty_box, enable_answers]] }

      topics_with_empty_box =
        page.topics.select { |topic| category_fields[topic.category_id]&.first }
      tagged_topic_ids = tagged_topic_ids(page, topics_with_empty_box)
      topics_with_empty_box.each do |topic|
        attachment = (by_topic[topic.id] ||= Attachment.new)
        attachment.can_have_answer =
          SiteSetting.allow_solved_on_all_topics ||
            (
              !topic.closed && !topic.archived &&
                (category_fields[topic.category_id].last || tagged_topic_ids.include?(topic.id))
            )
      end
      by_topic
    end

    def self.fields(_page, _topic, attachment)
      return {} if !SiteSetting.solved_enabled

      fields = { has_accepted_answer: !attachment&.answer_author_ids.nil? }
      fields[:can_have_answer] = attachment.can_have_answer unless attachment&.can_have_answer.nil?
      fields
    end

    def self.poster_user_ids(attachment)
      attachment&.answer_author_ids || []
    end

    def self.tagged_topic_ids(page, topics)
      return [] if SiteSetting.allow_solved_on_all_topics || SiteSetting.enable_solved_tags.blank?

      ids = topics.reject { |topic| topic.closed || topic.archived }.map(&:id)
      return [] if ids.empty?

      LatestQueries::TopicsWithSolvedTags.call(
        page.db,
        topic_ids: ids,
        names: SiteSetting.enable_solved_tags.split("|"),
      )
    end
    private_class_method :tagged_topic_ids
  end
end
