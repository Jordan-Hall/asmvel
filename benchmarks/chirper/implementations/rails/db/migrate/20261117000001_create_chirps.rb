class CreateChirps < ActiveRecord::Migration[8.1]
  def change
    create_table :chirps do |t|
      t.string :text, null: false
      t.references :author, null: false, foreign_key: true
      t.timestamps
    end
  end
end
