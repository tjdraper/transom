-- A sample of SQL, for the tests.
/* Made-up orders, in MySQL's
   flavor and then PostgreSQL's. */
CREATE TABLE IF NOT EXISTS `customers` (
    `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    `email` VARCHAR(255) NOT NULL UNIQUE,
    `credit` DECIMAL(10, 2) DEFAULT 0.00,
    `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`)
) ENGINE=InnoDB;

create table shop.orders (
    id serial primary key,
    customer_id bigint not null references customers (id) on delete cascade,
    status text not null default 'new' check (status in ('new', 'paid')),
    tags text[],
    notes jsonb,
    placed_on date not null,
    unique (customer_id, placed_on),
    constraint placed_after check (placed_on > '2000-01-01')
);

ALTER TABLE shop.orders ADD COLUMN total numeric(12, 2);
alter table shop.orders add foreign key (customer_id) references customers (id);
CREATE UNIQUE INDEX idx_orders_status ON shop.orders (status, placed_on DESC);

CREATE OR REPLACE VIEW open_orders AS
SELECT o.id, c.email AS buyer, o.total * 1.2e0 AS gross
FROM shop.orders AS o
INNER JOIN customers c ON c.id = o.customer_id
LEFT OUTER JOIN payments p USING (order_id)
WHERE o.status <> 'paid' AND o.total BETWEEN 10 AND 500
  AND c.email LIKE '%@example.com' AND p.id IS NULL;

with recent as (
    select customer_id, sum(total) as spent, count(*) as orders
    from shop.orders
    where placed_on >= date '2024-01-01' and notes ->> 'gift' is not null
    group by customer_id
    having count(*) > 1
)
select r.*, rank() over (partition by r.customer_id order by r.spent desc) as place,
    case when r.spent > 1000 then 'gold' when r.spent > 100 then 'silver' else null end as tier,
    coalesce(cast(r.spent as int), 0), r.spent::text
from recent r
where exists (select 1 from customers where id = r.customer_id)
order by place asc
limit 10 offset 20;

INSERT INTO customers (email, credit) VALUES ('a@example.com', 5), (E'b\n', ?);
update shop.orders set status = 'paid', total = total + 1 where id = $1 returning *;
delete from shop.orders where placed_on < CURRENT_DATE - interval '1 year';

BEGIN;
    UPDATE customers SET credit = credit - 25.50 WHERE id = 7;
COMMIT;

CREATE FUNCTION shop.total_for(customer bigint) RETURNS numeric AS $$
    select coalesce(sum(total), 0) from shop.orders where customer_id = customer
$$ LANGUAGE sql STABLE;

DROP TABLE IF EXISTS old_orders;
