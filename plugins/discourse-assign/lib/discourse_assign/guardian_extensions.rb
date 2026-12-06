# frozen_string_literal: true

module DiscourseAssign
  module GuardianExtensions
    def can_assign?(target = nil)
      return false if user.blank?
      return can_assign_target?(target) if target

      @can_assign ||= can_assign_globally? || scoped_assign_group_ids_for_user.present?
    end

    def can_assign_globally?
      @can_assign_globally ||=
        DiscourseAssign::AssignmentPermissions.can_assign_globally?(user) { user.group_ids }
    end

    private

    def can_assign_target?(target)
      return true if can_assign_globally?

      category_id = DiscourseAssign::AssignmentPermissions.category_id_for(target)
      return false if category_id.blank?

      (scoped_assign_group_ids_for_category(category_id) & user.group_ids).present?
    end

    def scoped_assign_group_ids_for_user
      DiscourseAssign::AssignmentPermissions.scoped_group_ids_for_user(user)
    end

    def scoped_assign_group_ids_for_category(category_id)
      @scoped_assign_group_ids_by_category ||= {}
      @scoped_assign_group_ids_by_category[
        category_id
      ] ||= DiscourseAssign::AssignmentPermissions.scoped_group_ids_for_category(category_id)
    end
  end
end
