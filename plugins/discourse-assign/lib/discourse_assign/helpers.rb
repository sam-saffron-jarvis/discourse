# frozen_string_literal: true

module DiscourseAssign
  module Helpers
    def self.build_assigned_to_user(user, topic)
      return if !user
      result = { username: user.username, avatar_template: user.avatar_template }
      result[:name] = user.name if SiteSetting.enable_names?
      result
    end

    def self.build_assigned_to_group(group, topic)
      return if !group

      {
        name: group.name,
        flair_bg_color: group.flair_bg_color,
        flair_color: group.flair_color,
        flair_icon: group.flair_icon,
        flair_upload_id: group.flair_upload_id,
      }
    end

    def self.build_indirectly_assigned_to(post_assignments, topic)
      post_assignments
        .map do |post_id, assigned_map|
          assigned_to = assigned_map[:assigned_to]
          note = assigned_map[:assignment_note]
          status = assigned_map[:assignment_status]
          post_number = assigned_map[:post_number]

          if assigned_to.is_a?(User)
            [
              post_id,
              {
                assigned_to: build_assigned_to_user(assigned_to, topic),
                post_number: post_number,
                assignment_note: note,
                assignment_status: status,
              },
            ]
          elsif assigned_to.is_a?(Group)
            [
              post_id,
              {
                assigned_to: build_assigned_to_group(assigned_to, topic),
                post_number: post_number,
                assignment_note: note,
                assignment_status: status,
              },
            ]
          end
        end
        .to_h
    end

    module TopicList
      EMPTY_FIELDS = {}.freeze
      Attachment = Struct.new(:can_assign, :assignments)

      def self.queue(page, pipeline)
        return if !SiteSetting.assign_enabled?

        viewer = page.viewer
        globally_allowed = AssignmentPermissions.can_assign_globally?(viewer) { page.group_ids }
        if viewer && !globally_allowed && page.group_ids.present? && page.category_ids.present?
          scoped =
            pipeline.call(
              TopicListQueries::CategoryAssignGroups,
              name: AssignmentPermissions::CATEGORY_ADDITIONAL_ASSIGN_ALLOWED_GROUPS,
              category_ids: page.category_ids,
            )
        end
        if globally_allowed || SiteSetting.assigns_public
          assignments = pipeline.call(TopicListQueries::Assignments, topic_ids: page.ids)
        end
        [globally_allowed, scoped, assignments]
      end

      def self.load(page, queued)
        globally_allowed, scoped, assignments = queued
        assignable_ids =
          if globally_allowed
            page.ids
          elsif scoped
            categories =
              AssignmentPermissions.scoped_category_ids_for_topic_list(page.group_ids, scoped.value)
            page.topics.filter_map { |topic| topic.id if categories.include?(topic.category_id) }
          else
            []
          end
        by_topic =
          (
            if assignments
              assignments.value
            else
              TopicListQueries::Assignments.call(page.db, topic_ids: assignable_ids)
            end
          )
        assignable_ids = assignable_ids.to_set
        page.ids.to_h { |id| [id, Attachment.new(assignable_ids.include?(id), by_topic[id])] }
      end

      def self.fields(page, topic, attachment)
        return EMPTY_FIELDS unless attachment

        fields = {}
        fields[:can_assign] = attachment.can_assign if page.viewer
        return fields unless attachment.assignments

        direct =
          attachment.assignments.find do |row|
            row.target_type == "Topic" && row.target_id == topic.id
          end
        indirect = {}
        attachment.assignments.each do |row|
          next unless row.target_type == "Post" && row.post_number && row.assignee_exists

          assignee =
            if row.assigned_to_type == "User"
              user_attributes(row)
            else
              Helpers.build_assigned_to_group(row, topic)
            end
          # The legacy list preload includes neither notes nor per-post statuses.
          indirect[row.target_id] = {
            assigned_to: assignee,
            post_number: row.post_number,
            assignment_note: nil,
            assignment_status: nil,
          }
        end
        fields[:indirectly_assigned_to] = indirect if indirect.present?

        if direct&.assignee_exists
          if direct.assigned_to_type == "User"
            fields[:assigned_to_user] = user_attributes(direct, direct: true)
          elsif direct.assigned_to_type == "Group"
            fields[:assigned_to_group] = { id: direct.assigned_to_id, name: direct.name }
          end
        end
        if SiteSetting.enable_assign_status && direct&.status.present?
          fields[:assignment_status] = direct.status
        end

        fields
      end

      def self.user_attributes(row, direct: false)
        avatar =
          if row.assigned_to_id == Discourse::SYSTEM_USER_ID && SiteSetting.logo_small &&
               SiteSetting.use_site_small_logo_as_system_avatar
            Discourse.store.cdn_url(SiteSetting.logo_small.url)
          else
            User.avatar_template(row.username, row.uploaded_avatar_id)
          end

        # BasicUserSerializer and the indirect-assignee helper use different key orders.
        if direct
          fields = { id: row.assigned_to_id, username: row.username }
          fields[:name] = row.name if SiteSetting.enable_names?
          fields[:avatar_template] = avatar
        else
          fields = { username: row.username, avatar_template: avatar }
          fields[:name] = row.name if SiteSetting.enable_names?
        end
        fields
      end
      private_class_method :user_attributes
    end
  end
end
