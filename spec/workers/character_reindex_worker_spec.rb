# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CharacterReindexWorker do
  let(:index) { TypesenseCharactersIndex }

  # Collections are named for the second they were made in, so each run gets a time of its own
  def reindex(at)
    Timecop.travel(at) { described_class.new.perform }
    live_collection
  end

  def live_collection
    Typesensual::Collection.new(index.alias_name)
  end

  def exists?(collection)
    Typesensual.collections.any? { |other| other.name == collection.name }
  end

  # The other specs stub the collection into place, so nothing else cleans up after a real alias
  after do
    index.collections.each { |made| made.delete! if made.version.to_i < 1.day.ago.to_i }
    Typesensual.client.aliases[index.alias_name].delete
  end

  it 'points the alias at a new collection holding every character' do
    create_list(:character, 2)

    expect(reindex(1.week.ago).num_documents).to eq(2)
  end

  it 'gives each character the popularity of its media as it stands now' do
    character = create(:character, name: 'Spike Spiegel')
    anime = create(:anime, user_count: 10)
    MediaCharacter.create!(character:, role: :supporting, media: anime)
    anime.update!(user_count: 500)

    documents = reindex(1.week.ago).typesense_collection.documents
    expect(documents[character.id.to_s].retrieve).to include('popularity' => 500)
  end

  it 'deletes the collection it replaced' do
    replaced = reindex(2.weeks.ago)
    reindex(1.week.ago)

    expect(exists?(replaced)).to be(false)
  end

  it 'is followed by a process which was already using the index' do
    allow(index).to receive(:collection).and_call_original
    reindex(2.weeks.ago)
    character = create(:character, name: 'Spike Spiegel')
    # Typesense refuses the search until a character in the index has media
    MediaCharacter.create!(character:, media: create(:anime))
    search = -> { CharacterSearchService.new({ name: ['spike'] }, {}).to_a }

    expect { reindex(1.week.ago) }.not_to change(&search).from([character])
  end

  context 'when Typesense rejects a character' do
    before { create(:character) }

    def failing_reindex
      allow(index).to receive(:index_many).and_return([{ 'success' => false, 'id' => '1' }])
      reindex(1.week.ago)
    end

    it 'raises, so the failure is reported' do
      reindex(2.weeks.ago)

      expect { failing_reindex }.to raise_error(/1 characters were rejected/)
    end

    it 'leaves the alias on the collection that was live' do
      live = reindex(2.weeks.ago)
      failing_reindex rescue nil # rubocop:disable Style/RescueModifier

      expect(live_collection.name).to eq(live.name)
    end

    it 'deletes the collection it could not fill' do
      reindex(2.weeks.ago)
      failing_reindex rescue nil # rubocop:disable Style/RescueModifier

      expect(index.collections.count { |c| c.version.to_i < 1.day.ago.to_i }).to eq(1)
    end
  end
end
