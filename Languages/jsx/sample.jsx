import { useState } from 'react';
import styled from 'styled-components';

const Card = styled.div`
    padding: 4px;
    &:hover { color: ${(props) => props.color}; }
`;

export function Orders({ orders, title = 'Orders', ...rest }) {
    const [isOpen, setIsOpen] = useState(false);

    if (!orders?.length) {
        return <p className="empty">None &amp; nothing</p>;
    }

    return (
        <>
            {/* A comment */}
            <h1 data-open={isOpen} aria-label="Title">{title}</h1>
            <Card {...rest} onClick={() => setIsOpen((open) => !open)}>
                {orders.map((order) => (
                    <Orders.Row key={order.id} order={order} disabled />
                ))}
                <svg:use xlink:href="#icon" />
                <input type="checkbox" checked={isOpen} />
            </Card>
        </>
    );
}
