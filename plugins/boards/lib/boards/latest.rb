# frozen_string_literal: true

require_relative "latest_queries"

module Boards
  module Latest
    def self.load(page)
      return {} if !SiteSetting.boards_enabled || page.ids.empty?

      auto_groups = Group::AUTO_GROUPS
      viewer_group_ids = page.group_ids.to_a + [auto_groups.fetch(:logged_in_users)]
      anonymous_group_ids = [auto_groups.fetch(:anonymous_users)]
      if !SiteSetting.granular_anonymous_and_logged_in_groups_permissions
        viewer_group_ids << auto_groups.fetch(:everyone)
        anonymous_group_ids << auto_groups.fetch(:everyone)
      end
      if page.viewer.id == Discourse::SYSTEM_USER_ID
        viewer_group_ids.concat(auto_groups.values_at(:admins, :staff, :moderators))
      end

      LatestQueries::TopicCards.call(
        page.db,
        topic_ids: page.ids,
        viewer_id: page.viewer.id,
        viewer_group_ids:,
        anonymous_group_ids:,
      ).group_by(&:topic_id)
    end

    def self.fields(_page, _topic, cards)
      return {} if cards.nil?

      memberships =
        cards
          .group_by(&:board_id)
          .values
          .sort_by do |board_cards|
            [board_cards.first.board_name.downcase, board_cards.first.board_id]
          end
          .map do |board_cards|
            board = board_cards.first
            {
              board_id: board.board_id,
              board_name: board.board_name,
              unicode_board_name: Emoji.gsub_emoji_to_unicode(board.board_name),
              board_slug: board.board_slug,
              cards:
                board_cards.map do |card|
                  {
                    card_id: card.card_id,
                    column_id: card.column_id,
                    column_title: card.column_title,
                    unicode_column_title: Emoji.gsub_emoji_to_unicode(card.column_title),
                    column_color: card.column_color,
                    column_icon: card.column_icon,
                  }
                end,
            }
          end
      { board_memberships: memberships }
    end
  end
end
