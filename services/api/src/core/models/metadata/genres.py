from typing import Optional
from uuid import UUID

from pydantic import BaseModel, Field


class Genre(BaseModel):
    """
    Musical genre node in the hierarchy tree.

    Root genres (Classical, Jazz, Rock, …) have no parent and define the
    broad analysis category. Leaves (Thrash Metal, Bebop, …) are specific
    styles. A Piece tagged at any depth is reachable via genre_descendants()
    in SQL, so querying "Rock" also returns Thrash Metal works.
    """

    id: Optional[UUID] = Field(default=None)
    name: str
    slug: Optional[str] = None          # url/code-safe: 'thrash-metal'
    parent_id: Optional[UUID] = None

    # Transient — populated when loaded with parent join; not stored.
    parent: Optional["Genre"] = Field(default=None, exclude=True)

    def __str__(self) -> str:
        return self.name

    def to_db(self) -> dict:
        return {
            "id": str(self.id) if self.id else None,
            "name": self.name,
            "slug": self.slug,
            "parent_id": str(self.parent_id) if self.parent_id else None,
        }

    @classmethod
    def from_db(cls, record: dict) -> "Genre":
        return cls(
            id=UUID(record["id"]) if record.get("id") else None,
            name=record["name"],
            slug=record.get("slug"),
            parent_id=UUID(record["parent_id"]) if record.get("parent_id") else None,
        )
