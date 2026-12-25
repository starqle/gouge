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
# @file_name spec/lib/gouge/active_model/concerns/user_stamp_spec.rb
# @author Giovanni Sakti
# @email giosakti@starqle.com
# @company PT. Starqle Indonesia
# @note unit test for ::Gouge::UserStamp
# =============================================================================

module Gouge
  RSpec.describe UserStamp do
    class StampUser < ::ActiveRecord::Base
      cattr_accessor :current_user_id
    end

    class Note < ::ActiveRecord::Base
      has_user_stamp user_stamp_class: StampUser
    end

    # A callback that is declared after the stamps, and changes the row late.
    class LateNote < ::ActiveRecord::Base
      self.table_name = "notes"
      has_user_stamp user_stamp_class: StampUser
      before_save { self.text = "late" }
    end

    before(:all) do
      ::ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
      ::ActiveRecord::Schema.verbose = false
      ::ActiveRecord::Schema.define do
        create_table :notes do |t|
          t.string :text
          t.integer :created_by_id
          t.integer :updated_by_id
          t.timestamps
        end
      end
    end

    def stamps(note)
      note.class.where(id: note.id).pluck(:created_by_id, :updated_by_id).first
    end

    def writes
      statements = []
      collector = ->(*, payload) { statements << payload[:sql][/\A(INSERT|UPDATE)/] }
      ActiveSupport::Notifications.subscribed(collector, "sql.active_record") { yield }
      statements.compact
    end

    before(:each) { StampUser.current_user_id = 1 }

    it "names the user on a new row, in the row's own INSERT" do
      note = nil

      expect(writes { note = Note.create!(text: "new") }).to eq %w(INSERT)
      expect(stamps(note)).to eq [1, 1]
    end

    it "names the user who changed the row, in the row's own UPDATE" do
      note = Note.create!(text: "new")
      StampUser.current_user_id = 2

      expect(writes { note.update!(text: "changed") }).to eq %w(UPDATE)
      expect(stamps(note)).to eq [1, 2]
    end

    it "names the user of a save without changes, and leaves updated_at alone" do
      note = Note.create!(text: "new")
      note.update_column(:updated_at, 1.hour.ago)
      StampUser.current_user_id = 2

      expect { Note.find(note.id).save! }.not_to change { Note.find(note.id).updated_at }
      expect(stamps(note)).to eq [1, 2]
    end

    it "writes nothing when the same user saves without changes" do
      note = Note.create!(text: "new")

      expect(writes { Note.find(note.id).save! }).to be_empty
    end

    it "writes once when the user's id comes as a text" do
      StampUser.current_user_id = "1"

      expect(writes { Note.create!(text: "new") }).to eq %w(INSERT)
    end

    it "names the user when only a later callback changes the row" do
      note = LateNote.create!(text: "new")
      LateNote.where(id: note.id).update_all(text: "early")
      StampUser.current_user_id = 2

      LateNote.find(note.id).save!

      expect(stamps(note)).to eq [1, 2]
      expect(LateNote.find(note.id).text).to eq "late"
    end

    it "empties the name when nobody is signed in" do
      note = Note.create!(text: "new")
      StampUser.current_user_id = nil

      note.update!(text: "changed")

      expect(stamps(note)).to eq [1, nil]
    end
  end
end
