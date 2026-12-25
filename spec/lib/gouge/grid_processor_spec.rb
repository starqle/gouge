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
# @file_name spec/lib/gouge/grid_processor_spec.rb
# @author Giovanni Sakti
# @email giosakti@starqle.com
# @company PT. Starqle Indonesia
# @note unit test for grid_processor
# =============================================================================

# Stands in for will_paginate, which the host application brings.
ActiveRecord::Relation.class_eval do
  def paginate(page:, per_page:, total_entries: nil)
    limit(per_page).offset((page - 1) * per_page).extending do
      define_method(:total_entries) { total_entries }
    end
  end
end

module Gouge
  RSpec.describe GridProcessor do
    class Widget < ::ActiveRecord::Base
    end

    before(:all) do
      ::ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
      ::ActiveRecord::Schema.verbose = false
      ::ActiveRecord::Schema.define do
        create_table :widgets do |t|
          t.string :name
          t.integer :qty
          t.string :note
        end
      end
      Widget.create!(name: "O'Brien", qty: 1)
      Widget.create!(name: "Alpha", qty: 2)
      Widget.create!(name: "Beta", qty: 3)
    end

    def widgets(opts = {})
      grid = Class.new { include GridProcessor }.new
      grid.process_grid({
        klass: Widget,
        column_defs: [{field: "name", traversed_by_q: "true"}, {field: "qty"}],
        sort_info: {fields: ["name"], directions: ["ASC"]}
      }.merge(opts))
    end

    def names(opts = {})
      widgets(opts).map(&:name)
    end

    def count_queries
      queries = 0
      counter = lambda { |*, payload| queries += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      queries
    end

    describe '#process_grid' do
      it "finds a text that holds a quote" do
        expect(names(filter_params: {name_cont: "O'Br"})).to eq ["O'Brien"]
        expect(names(filter_params: {name_match: "O'Brien"})).to eq ["O'Brien"]
        expect(names(q: "O'Br")).to eq ["O'Brien"]
      end

      it "compares a number, sent as a number or as text" do
        expect(names(filter_params: {qty_eq: 2})).to eq ["Alpha"]
        expect(names(filter_params: {qty_eq: "2"})).to eq ["Alpha"]
        expect(names(filter_params: {qty_gteq: "2"})).to eq ["Alpha", "Beta"]
        expect(names(filter_params: {qty_lt: "2"})).to eq ["O'Brien"]
        expect(names(filter_params: {qty_gteq: "1.5"})).to eq ["Alpha", "Beta"]
      end

      # PostgreSQL has no lower() for a number. SQLite has, so this reads the SQL.
      it "compares a number with a text column as a text" do
        expect(widgets(filter_params: {name_match: 1234}).to_sql).to include("LIKE lower('1234')")
      end

      it "matches any value of a list" do
        expect(names(filter_params: {name_in: ["Alpha", "O'Brien"]})).to eq ["Alpha", "O'Brien"]
        expect(names(filter_params: {qty_in: [2, 3]})).to eq ["Alpha", "Beta"]
      end

      # Each value below became part of the query while it was written into
      # the SQL as it came.
      it "reads a filter value as a value, whatever it holds" do
        expect(names(filter_params: {name_cont: "zzz%') OR 1=1 --"})).to eq []
        expect(names(filter_params: {name_match: "zzz') OR 1=1 --"})).to eq []
        expect(names(filter_params: {qty_eq: "0 OR 1=1"})).to eq []
        expect(names(filter_params: {qty_gt: "99 OR 1=1"})).to eq []
        expect(names(filter_params: {name_in: ["zzz') OR 1=1 --"]})).to eq []
      end

      it "reads the quick search text as a value, whatever it holds" do
        expect(names(q: "zzz%') OR 1=1 --")).to eq []
      end

      it "takes a column name, with or without its table, and a name from the lookup" do
        expect(names(sort_info: {fields: ["widgets.qty"], directions: ["desc"]})).to eq ["Beta", "Alpha", "O'Brien"]
        expect(names(
          field_lookup: {upper_name: "upper(widgets.name)"},
          sort_info: {fields: ["upper_name"], directions: ["DESC"]}
        )).to eq ["O'Brien", "Beta", "Alpha"]
      end

      # The request names the columns and the sort, so neither may hold SQL.
      it "refuses a field that is not a column name" do
        expect { names(column_defs: [{field: "name"}, {field: "(SELECT 1)"}]) }.to raise_error(/Invalid field/)
        expect { names(sort_info: {fields: ["(SELECT 1)"], directions: ["ASC"]}) }.to raise_error(/Invalid field/)
      end

      it "tells the total of every page, and reads one page" do
        expect(widgets(per_page: 10, page: 2).total_entries).to eq 3
        expect(names(per_page: 10, page: 2)).to eq []
      end

      it "gives every row when paging is off" do
        expect(names(enable_paging: "false")).to eq ["Alpha", "Beta", "O'Brien"]
      end

      it "counts the groups of a grouped list" do
        grouped = {
          column_defs: [{field: "many"}, {field: "total"}],
          field_lookup: {many: "widgets.qty > 1", total: "SUM(widgets.qty)"},
          sort_info: {fields: ["total"], directions: ["DESC"]},
          group_by_query: "widgets.qty > 1"
        }

        expect(widgets(grouped).total_entries).to eq 2
        expect(widgets(grouped).map(&:total)).to eq [5, 1]
      end

      it "counts every group when the last grouped column is the same in all of them" do
        grouped = {group_by_query: "widgets.name, widgets.qty, widgets.note"}

        expect(widgets(grouped).total_entries).to eq 3
        expect(names(grouped.merge(enable_paging: "false"))).to eq ["Alpha", "Beta", "O'Brien"]
      end

      it "gives no rows and a total of zero for a grouped list without a match" do
        grouped = {group_by_query: "widgets.name, widgets.qty", q: "nothing"}

        expect(widgets(grouped).total_entries).to eq 0
        expect(names(grouped)).to eq []
      end

      it "counts once and reads the page once" do
        expect(count_queries { widgets.to_a }).to eq 2
        expect(count_queries { widgets(group_by_query: "widgets.name, widgets.qty").to_a }).to eq 2
      end

      it "refuses a sort direction other than ASC and DESC" do
        expect { names(sort_info: {fields: ["name"], directions: ["ASC, (SELECT 1)"]}) }.to raise_error(/Invalid sort direction/)
      end
    end

    describe '#process_subquery_grid' do
      pending
    end
  end
end
