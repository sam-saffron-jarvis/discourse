# frozen_string_literal: true

RSpec.describe TopicListData::Auth::CookieToken do
  fab!(:user)

  it "blocks marking a cookie seen and rotating it under Rails write prevention" do
    token = UserAuthToken.generate!(user_id: user.id)
    original_hash = token.auth_token
    ActiveRecord::Base.connected_to(role: ActiveRecord.writing_role, prevent_writes: true) do
      Qsql.with do |db|
        TopicListData.with_db(db.unprepared) do
          cookie = described_class.lookup(token.unhashed_auth_token, nil)
          expect do
            described_class.lookup(token.unhashed_auth_token, seen: true)
          end.to raise_error(ActiveRecord::ReadOnlyError)
          expect { cookie.rotate!(nil) }.to raise_error(ActiveRecord::ReadOnlyError)
        end
      end
    end
    expect(token.reload).to have_attributes(auth_token_seen: false, auth_token: original_hash)
  end
end
