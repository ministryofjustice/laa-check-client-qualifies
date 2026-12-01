class EmbeddedHeaderComponent < MojComponent::HeaderComponent
  def initialize(header_username: nil, **options)
    @header_username = header_username
    super(**options)
  end

  def navigation_items
    items = super
    return items unless @header_username.is_a?(String) && @header_username.present?

    username_item = helpers.tag.li(
      @header_username,
      class: "moj-header__navigation-item embedded-header__username",
    )
    [username_item, *items]
  end
end
