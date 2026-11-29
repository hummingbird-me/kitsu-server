# frozen_string_literal: true

# Rebuilds the characters search index in a new collection and switches the alias over to it.
# A character's popularity is only worked out when it is indexed, so this is what keeps it up with
# its media as they gain users.
class CharacterReindexWorker
  include Sidekiq::Worker

  # A failure is reported and next week's run starts from scratch, so there is nothing to retry
  sidekiq_options queue: 'eventually', retry: false

  def perform
    index = TypesenseCharactersIndex
    previous = live_collection(index)
    collection = index.create!
    failures = index.index_many(Character.ids, collection:)

    # Typesense can reject every document after a bad one, so a partial index never goes live
    if failures.any?
      collection.delete!
      raise "#{failures.size} characters were rejected, starting with #{failures.first.to_json}"
    end

    # A character created while this ran is in the old collection only, so it goes missing from
    # search until next week. They are added rarely enough to live with that.
    index.update_alias!(collection)
    previous&.delete!
  end

  private

  def live_collection(index)
    Typesensual::Collection.new(index.alias_name)
  rescue Typesense::Error::ObjectNotFound
    nil # Nothing has been indexed yet, so there is nothing to replace
  end
end
