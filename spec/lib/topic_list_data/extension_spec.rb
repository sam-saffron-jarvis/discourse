# frozen_string_literal: true

RSpec.describe TopicListData do
  let(:loader) { Module.new }

  before { allow(described_class).to receive(:extensions).and_return({}) }

  it "rejects duplicate extension names at registration" do
    described_class.register(:first, loader:, fields: [:plugin_field])
    expect { described_class.register(:first, loader:, fields: [:other_field]) }.to raise_error(
      ArgumentError,
      /extension already registered: first/,
    )
  end

  it "reserves core fields even when they are not on every Latest response" do
    expect { described_class.register(:first, loader:, fields: [:op_liked]) }.to raise_error(
      ArgumentError,
      /fields already reserved: op_liked/,
    )
  end

  it "rejects a field owned by another extension" do
    described_class.register(:first, loader:, fields: [:plugin_field])
    expect { described_class.register(:second, loader:, fields: [:plugin_field]) }.to raise_error(
      ArgumentError,
      /fields already reserved: plugin_field/,
    )
  end

  it "raises when an extension returns a field it does not own" do
    allow(loader).to receive(:fields).and_return(other_field: true)
    described_class.register(:first, loader:, fields: [:plugin_field])
    extension = described_class.extensions.fetch(:first)
    page = TopicListData::Page.new(nil, nil, nil, {}, nil)
    page.instance_variable_set(:@extensions, [[extension, {}]])

    expect { page.plugin_fields(Struct.new(:id).new(1)) }.to raise_error(
      ArgumentError,
      /extension first returned undeclared field :other_field/,
    )
  end
end
