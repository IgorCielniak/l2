# dbview_complete - what Tab offers in the SQL line of `l2 dbview`
# (tools/l2dbview.sl), and the names of tables and columns as SQL writes them
#
#   f "SELECT na FROM users" 9 dbq_complete     # list from: "name", at byte 7
#
# A name begun with a quote is a name only.  After `t.` it is the columns of t (a table or what FROM calls it), after
# FROM and JOIN the tables, else the columns of the tables that the statement
# names (of all when it names none yet), the tables, and SQL's words.

import stdlib.sl
import str.sl
import strbuf.sl
import dbview.sl

const DBQ_WORDS "SELECT FROM WHERE GROUP BY ORDER HAVING LIMIT OFFSET DISTINCT AS JOIN LEFT INNER CROSS ON AND OR NOT NULL IS IN BETWEEN LIKE GLOB ESCAPE COLLATE NOCASE CASE WHEN THEN ELSE END CAST ASC DESC NULLS FIRST LAST"
const DBQ_CALLS "count( sum( avg( min( max( total( group_concat( abs( round( length( lower( upper( substr( trim( ltrim( rtrim( replace( instr( coalesce( ifnull( nullif( iif( typeof( hex( sign("

#__dbc_part? [* | b:int] -> [* | flag:flag]
# Whether the byte is one of a name.
word __dbc_part? let b in b is_alpha? b is_digit? or b '_' == or b 127 > or end end

#__dbc_has? [*, words:str | s:str] -> [* | flag:flag]
# Whether s is one of the words between blanks.
word __dbc_has?
    let words:str s:str in
        while words.len do
            words ' ' str_cut drop let one:str rest:str in
                one s streq_ci if 1 ret end
                rest words!
            end
        end
        0
    end
end

#dbq_sql_name [*, sb:ptr | name:str] -> [* | sb:ptr]
# Appends the name, in quotes when it needs them.
word dbq_sql_name
    let sb name:str in
        name.len 0 == if 1 else name.ptr u8@ is_digit? DBQ_WORDS name __dbc_has? or "table index union with using natural values set" name __dbc_has? or end let quote in
            name.len for i in name.ptr i + u8@ __dbc_part? not if 1 quote! end end
            quote not if sb name strbuf_append ret end
            sb '"' strbuf_append_char sb!
            name.len for i in
                name.ptr i + u8@ let b in b '"' == if sb '"' strbuf_append_char sb! end sb b strbuf_append_char sb! end
            end
            sb '"' strbuf_append_char
        end
    end
end

#__dbc_token [*, text:str | at:int] -> [*, at:int | token:str]
# The next name or sign from there on (a name without its quotes, a text as
# one sign), and where it ends: -1 when there is none.
word __dbc_token
    let text:str at in
        while at text.len < if text.ptr at + u8@ 33 < else 0 end do at 1 + at! end
        at text.len >= if -1 "" ret end
        text.ptr at + u8@ let b in
            b '"' == b '\'' == or if
                at 1 + let from in
                    from at!
                    while at text.len < if text.ptr at + u8@ b != else 0 end do at 1 + at! end
                    at 1 + b '"' == if text.ptr from + at from - else text.ptr from 1 - + 1 end ret
                end
            end
            b __dbc_part? not if at 1 + text.ptr at + 1 ret end
            at let from in
                while at text.len < if text.ptr at + u8@ __dbc_part? else 0 end do at 1 + at! end
                at text.ptr from + at from -
            end
        end
    end
end

#__dbc_table [*, f:DbvFile | name:str] -> [* | t:SqTable]
# The table called so, 0 for none.
word __dbc_table
    let f:DbvFile name:str in
        f.db@ sq_table_count for i in
            f.db@ i sq_table_at let t:SqTable in t.name@ name streq_ci if t ret end end
        end
        0 as SqTable
    end
end

#__dbc_called [*, f:DbvFile, text:str | name:str] -> [* | t:SqTable]
# The table that the statement calls so: `users u`, `users AS u`, or its own
# name.
word __dbc_called
    0 as SqTable 0 let f:DbvFile text:str name:str last:SqTable at in
        begin
            text at __dbc_token let next token:str in
                next 0 < if break end
                next at!
                last if token name streq_ci else 0 end if last ret end
                token "as" streq_ci not if f token __dbc_table last! end
            end
        again
        f name __dbc_table
    end
end

#__dbc_offer [*, list:ptr, prefix:str | one:str] -> [* | list:ptr]
# Adds it when it begins so and is not there.
word __dbc_offer
    let list prefix:str one:str in
        one.len prefix.len >= if one.ptr prefix.len prefix streq_ci else 0 end not if list ret end
        list one strlist_index_of 0 >= if list ret end
        list one str_copy strlist_push
    end
end

#__dbc_offer_name [*, list:ptr, prefix:str | name:str] -> [* | list:ptr]
# The same with a name, which may need quotes.
word __dbc_offer_name
    let list prefix:str name:str in
        name.len prefix.len >= if name.ptr prefix.len prefix streq_ci else 0 end not if list ret end
        name.len 8 + strbuf_new name dbq_sql_name let sb in
            list "" sb strbuf_str __dbc_offer
            sb strbuf_free
        end
    end
end

#__dbc_columns [*, list:ptr, prefix:str | t:SqTable] -> [* | list:ptr]
word __dbc_columns
    let list prefix:str t:SqTable in
        t sq_column_count for i in list prefix t i sq_column_at SqColumn.name@ __dbc_offer_name list! end
        list
    end
end

#__dbc_words [*, list:ptr, prefix:str | words:str] -> [* | list:ptr]
word __dbc_words
    let list prefix:str words:str in
        while words.len do
            words ' ' str_cut drop let one:str rest:str in
                list prefix one __dbc_offer list!
                rest words!
            end
        end
        list
    end
end

#dbq_offers_free [* | list:ptr] -> [*]
word dbq_offers_free
    let list in
        list strlist_len for i in list i strlist_get str_free end
        list strlist_free
    end
end

#dbq_complete [*, f:DbvFile, text:str | cursor:int] -> [*, list:ptr | from:int]
# What can be in place of the text from `from` to the cursor (free the list
# with dbq_offers_free).
word dbq_complete
    strlist_new let f:DbvFile text:str cursor list in
        cursor let from in
            while from 0 > if text.ptr from + 1 - u8@ __dbc_part? else 0 end do from 1 - from! end
            text.ptr from + cursor from - let prefix:str in
                # what is before it; none of it in a text
                0 "" "" let at before:str dot:str in
                    begin
                        text.ptr from at __dbc_token let next token:str in
                            next 0 < if break end
                            token "'" streq next from > and if list from ret end
                            next from > if from 1 - from! else before dot! token before! end
                            next at!
                        end
                    again
                    before "." streq if list prefix f text dot __dbc_called let t:SqTable in t if t __dbc_columns else 2drop end end from ret end
                    f.db@ let db:Sqlite in
                        before "from" streq_ci before "join" streq_ci or not if
                            0 let named in
                                2 for turn in
                                    0 at!
                                    turn if named if break end
                                        db sq_table_count for i in list prefix db i sq_table_at __dbc_columns list! end
                                    else
                                        begin
                                            text at __dbc_token let next token:str in
                                                next 0 < if break end
                                                next at!
                                                f token __dbc_table let t:SqTable in t if list prefix t __dbc_columns list! 1 named! end end
                                            end
                                        again
                                    end
                                end
                            end
                            prefix.len if text.ptr from + u8@ '"' != else 0 end if list prefix DBQ_WORDS __dbc_words prefix DBQ_CALLS __dbc_words list! end
                        end
                        db sq_table_count for i in list prefix db i sq_table_at SqTable.name@ __dbc_offer_name list! end
                    end
                    list from
                end
            end
        end
    end
end
must-use
