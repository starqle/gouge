# =============================================================================
# Copyright (c) 2010-2016 All Right Reserved, http://starqle.com/
#
# This source is subject to the Starqle Permissive License.
# Please see the License.txt file for more information.
# All other rights reserved.
#
# THIS CODE AND INFORMATION ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY
# KIND, EITHER EXPRESSED OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
# IMPLIED WARRANTIES OF MERCHANTABILITY AND/OR FITNESS FOR A
# PARTICULAR PURPOSE.
#
# @file_name lib/gouge/active_model/concerns/user_stamp.rb
# @author Giovanni Sakti
# @email giosakti@starqle.com
# @company PT. Starqle Indonesia
# @note Gouge::UserStamp concern
# =============================================================================

module Gouge
  module UserStamp
    extend ::ActiveSupport::Concern

    included do
      belongs_to :created_by, class_name: "User", optional: true
      belongs_to :updated_by, class_name: "User", optional: true
      before_save :stamp_user
      after_save :stamp_unwritten_save
    end

    # The stamps go into the row's own INSERT or UPDATE.
    def stamp_user
      return unless new_record? || has_changes_to_save?

      user_id = self.class.user_stamp_class.current_user_id
      self.created_by_id = user_id if new_record?
      self.updated_by_id = user_id
    end

    # A save that found nothing to change sends no UPDATE of its own. It still
    # names the user who saved last, and leaves updated_at alone.
    def stamp_unwritten_save
      user_id = self.class.type_for_attribute("updated_by_id").cast(self.class.user_stamp_class.current_user_id)
      update_column(:updated_by_id, user_id) unless updated_by_id == user_id
    end

    module ClassMethods
      # NOP
    end
  end
end
