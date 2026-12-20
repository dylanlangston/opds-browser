local Placeholder = dofile('src/ui/placeholder.lua')

eq(Placeholder.initials('Dune'), 'D', 'one word')
eq(Placeholder.initials('Dune Messiah'), 'DM', 'two words')
eq(Placeholder.initials('The Left Hand of Darkness'), 'TL', 'leading article kept short')
eq(Placeholder.initials(''), '?', 'empty title')

eq(Placeholder.hash('Dune'), Placeholder.hash('Dune'), 'hash is deterministic')
ne(Placeholder.hash('Dune'), Placeholder.hash('Dune Messiah'), 'hash varies with the name')
