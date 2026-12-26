#!/bin/bash
# The database files that test_sqlite.sl reads where sqlite3 is not installed,
# made with sqlite3 3.46.1.  Run it in this directory to make them again; the
# tests compare with what is written below, not with the bytes.
set -e
rm -f ./*.db ./*.db-wal ./*.db-journal ./*.db-shm

# all kinds of tables and values, on small pages: trees of three levels, rows
# over several pages, rows from before a column was added
sqlite3 -batch kinds.db <<'SQL'
pragma page_size=512;
create table people(id integer primary key, name text collate nocase unique, age int, w real, note);
create index people_age on people(age desc, name collate rtrim);
create table word(w text, lang text, n int, primary key(lang, w)) without rowid;
create index word_n on word(n);
create table empty(a, b);
create view old as select * from people where age > 60;
create trigger tr after delete on people begin delete from empty; end;
with recursive n(i) as (select 1 union all select i+1 from n where i<200)
  insert into people select i*3, 'p'||i, i*7%90, i*0.25, null from n;
insert into people values(-5, 'Zoe ', null, 1e300, x'00ff10');
insert into people values(1000000000000, 'łódź', -129, -2.5, printf('%.*c', 3000, 'n'));
insert into people values(9223372036854775807, 'last', 8388608, 9007199254740993, 'x''y');
insert into people values(2000, 'ints', 0, 0, 140737488355327), (2001, 'more', 1, 1, -140737488355329), (2002, 'text', '12x', '3.5', '12');
alter table people add column city text default 'Kraków';
alter table people add column score real default 5;
insert into people(id, name, city) values(3000, 'new', 'Gdynia');
delete from people where id between 100 and 300;
insert into word values('dom','pl',1),('kot','pl',2),('house','en',1),('cat','en',2),('Haus','de',1);
insert into word select 'w'||id, 'xx', id from people where id between 0 and 90;
SQL

# UTF-16, bytes reserved at the pages' ends
sqlite3 -batch utf16.db <<'SQL'
pragma page_size=1024;
pragma encoding='UTF-16be';
create table x(a);
.filectrl reserve_bytes 24
vacuum;
drop table x;
create table t(a text collate nocase, b text, c text collate rtrim);
create index ta on t(a);
create index tb on t(b);
create index tc on t(c);
insert into t values('Żuk','ab','end  '),('ALA','żuk','end'),('ala','Ab','enc'),('😀 smile','😀','end a'),('zebra','～','');
SQL

# a program stopped before it copied its WAL file, with a change it did not
# commit; and one stopped in the middle of a transaction
sqlite3 -batch live.db >/dev/null <<'SQL'
pragma page_size=512;
pragma journal_mode=wal;
pragma wal_autocheckpoint=0;
create table t(id integer primary key, a);
insert into t values(1,'first');
pragma wal_checkpoint(truncate);
insert into t values(2,'second');
create table late(b);
insert into late values('in the WAL only');
pragma cache_size=2;
begin;
update t set a='not committed';
with recursive n(i) as (select 1 union all select i+1 from n where i<1500) insert into late select i from n;
.shell cp live.db wal.db; cp live.db-wal wal.db-wal
SQL
sqlite3 -batch live2.db >/dev/null <<'SQL'
pragma page_size=512;
create table t(id integer primary key, a);
with recursive n(i) as (select 1 union all select i+1 from n where i<300) insert into t(a) select 'row '||i from n;
pragma cache_size=2;
begin;
update t set a='half';
.shell cp live2.db hot.db; cp live2.db-journal hot.db-journal
SQL
rm -f live.db* live2.db*
