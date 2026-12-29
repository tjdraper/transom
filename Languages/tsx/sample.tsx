import React, { type FC, useState } from 'react';

type Props<T> = {
    items: readonly T[];
    render: (item: T, index: number) => React.ReactNode;
    title?: string;
};

export default function List<T extends { id: string }>({ items, render, title = 'All' }: Props<T>) {
    const [selected, setSelected] = useState<T | null>(null);
    const count: number = items.length;

    return (
        <section className="list" onKeyDown={(event: React.KeyboardEvent) => event.preventDefault()}>
            <h2>{title} &middot; {count}</h2>
            {items.map((item, index) => (
                <List.Item<T> key={item.id} isSelected={item === selected} onSelect={() => setSelected(item)}>
                    {render(item, index)}
                </List.Item>
            ))}
            <Empty shown={!count} />
        </section>
    );
}

export const Name: FC<{ name: string }> = ({ name }) => <strong>{name as string}</strong>;
