# What the site keeps: people and their notes, in one SQLite file.

import stdlib.sl
import sqlite/sqlite.sl
import sqlite/tables.sl
import password.sl
import web/login.sl

type PersonId int
struct Person
    field id PersonId
    field name str
    field password str          # password_hash's text
end
table people of Person
    unique name
    nocase name
end

type NoteId int
struct Note
    field id NoteId
    field person PersonId
    field text str
    field done bool
end
table notes of Note
    index person
    references people person
end

query person-named(name:str) -> Person
    SELECT * FROM people WHERE name = {name}
end

query notes-of(person:PersonId, search:str, skip:int, most:int) -> List(Note)
    SELECT * FROM notes WHERE person = {person} AND instr(lower(text), lower({search}))
    ORDER BY id DESC LIMIT {most} OFFSET {skip}
end

[*, db:Sqlite, name:str | password:str] -> [* | id:PersonId]
word person-add
    password_hash let db:Sqlite name:str kept:str in
        defer kept str_free end
        people.new let p:Person in name p.name! kept p.password! db p people.add end
    end
end

[*, db:Sqlite, person:PersonId | text:str] -> [* | id:NoteId]
word note-add
    let db:Sqlite person:PersonId text:str in
        notes.new let n:Note in person n.person! text n.text! db n notes.add end
    end
end

# The note, 0 when it is not this person's.
[*, db:Sqlite, person:PersonId | id:NoteId] -> [* | n:Note|0]
word note-of
    let db:Sqlite person:PersonId id:NoteId in
        db id notes.get let n:Note in n and-if n.person@ person == end if n else 0 as Note end end
    end
end
