-- +goose Up

-- "και non-binary" is a woman's choice as much as a non-binary person's
-- (IDEAS §1.4). 00049 let only the latter make it.
ALTER TABLE users DROP CONSTRAINT users_women_only_nb_gender;
ALTER TABLE users ADD CONSTRAINT users_women_only_nb_gender
    CHECK (NOT women_only_nb OR gender IN ('female', 'non_binary'));

-- +goose Down

ALTER TABLE users DROP CONSTRAINT users_women_only_nb_gender;
UPDATE users SET women_only_nb = false WHERE women_only_nb AND gender IS DISTINCT FROM 'non_binary';
ALTER TABLE users ADD CONSTRAINT users_women_only_nb_gender
    CHECK (NOT women_only_nb OR gender = 'non_binary');
