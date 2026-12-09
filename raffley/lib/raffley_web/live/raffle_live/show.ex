defmodule RaffleyWeb.RaffleLive.Show do
  use RaffleyWeb, :live_view

  alias Raffley.Raffles
  alias Raffley.Tickets
  alias Raffley.Tickets.Ticket
  alias RaffleyWeb.Presence

  import RaffleyWeb.CustomComponents

  on_mount {RaffleyWeb.UserAuth, :mount_current_scope}

  def mount(_params, _session, socket) do
    # IO.inspect(self(), label: "MOUNT")
    # raffle = Raffles.get_raffle(id)

    # socket =
    #   socket
    #   |> assign(:raffle, raffle)
    #   |> assign(:page_title, raffle.prize)

    changeset = Ecto.Changeset.change(%Ticket{})

    socket = assign(socket, :form, to_form(changeset))

    {:ok, socket}
  end

  def handle_params(%{"id" => id}, _uri, socket) do
    # IO.inspect(self(), label: "HANDLE PARAMS")
    %{current_scope: current_scope} = socket.assigns

    if connected?(socket) do
      Raffles.subscribe(id)

      if current_scope do
        Presence.track_user(id, current_scope)

        Presence.subscribe(id)
      end
    end

    presences =
      Presence.list_users(id)

    raffle = Raffles.get_raffle!(id)

    tickets = Raffles.list_tickets(raffle)

    socket =
      socket
      |> assign(:raffle, raffle)
      |> stream(:tickets, tickets)
      |> stream(:presences, presences)
      |> assign(:ticket_count, Enum.count(tickets))
      |> assign(:ticket_sum, Enum.sum_by(tickets, fn t -> t.price end))
      |> assign(:page_title, raffle.prize)
      # |> assign(:featured_raffles, Raffles.featured_raffles(raffle))
      |> assign_async(:featured_raffles, fn ->
        {:ok, %{featured_raffles: Raffles.featured_raffles(raffle)}}
        # {:error, "Out to lunch"}
      end)

    {:noreply, socket}
  end

  def render(assigns) do
    # IO.inspect(self(), label: "RENDER")

    ~H"""
    <%!-- <pre class="mb-10">
      {inspect(@presences, pretty: true)}
    </pre> --%>
    <pre :if={false}>
    <%= inspect(@featured_raffles, pretty: true) %>
    </pre>
    <pre :if={false}>{inspect(@form.errors, pretty: true)}</pre>

    <Layouts.app flash={@flash}>
      <div class="raffle-show">
        <.banner :if={@raffle.winning_ticket}>
          <.icon name="hero-sparkles-solid" /> Ticket #{@raffle.winning_ticket.id} Wins!
          <:details>
            {@raffle.winning_ticket.comment}
          </:details>
        </.banner>
        <div class="raffle">
          <img src={@raffle.image_path} />
          <section>
            <.badge status={@raffle.status} />
            <header>
              <div class="">
                <h2>{@raffle.prize}</h2>
                <h3>{@raffle.charity.name}</h3>
              </div>
              <div class="price">
                ${@raffle.ticket_price} / ticket
              </div>
            </header>
            <div class="totals">
              {@ticket_count} Tickets Sold &bull; ${@ticket_sum} Raised
            </div>
            <div class="description">
              {@raffle.description}
            </div>
          </section>
        </div>

        <div class="activity">
          <div class="left">
            <div :if={@raffle.status == :open}>
              <%= if @current_scope do %>
                <.form for={@form} id="ticket-form" phx-change="validate" phx-submit="save">
                  <.input field={@form[:comment]} placeholder="Comment..." autofocus />
                  <.button>Get A Ticket</.button>
                </.form>
              <% else %>
                <.link href={~p"/users/log-in"} class="button">
                  Log In To Get A Ticket
                </.link>
              <% end %>
            </div>
            <div id="tickets" phx-update="stream">
              <.ticket
                :for={{dom_id, ticket} <- @streams.tickets}
                ticket={ticket}
                id={dom_id}
              />
            </div>
          </div>
          <div class="right">
            <.featured_raffles raffles={@featured_raffles} />
            <.raffle_watchers :if={@current_scope} presences={@streams.presences} />
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  def raffle_watchers(assigns) do
    ~H"""
    <section>
      <h4>Who's Here?</h4>
      <ul class="presences" id="raffle-watchers" phx-update="stream">
        <li :for={{dom_id, %{id: username, metas: metas}} <- @presences} id={dom_id}>
          <.icon name="hero-user-circle-solid" class="w-5 h-5" />
          {username} ({length(metas)})
        </li>
      </ul>
    </section>
    """
  end

  def featured_raffles(assigns) do
    ~H"""
    <section>
      <h4>Featured Raffles</h4>
      <%!-- <div :if={@raffles.loading} class="loading">
        <div class="spinner"></div>
      </div>
      <div :if={@raffles.failed} class="failed">
        Yikes
      </div>
      <ul :if={@raffles.ok?} class="raffles">
        <li :for={raffle <- @raffles.result}>
          <.link navigate={~p"/raffles/#{raffle}"}>
            <img src={raffle.image_path} /> {raffle.prize}
          </.link>
        </li>
      </ul> --%>
      <.async_result :let={result} assign={@raffles}>
        <:loading>
          <div class="loading">
            <div class="spinner"></div>
          </div>
        </:loading>
        <:failed :let={{:error, reason}}>
          <div class="failed">
            Yikes: {reason}
          </div>
        </:failed>
        <ul class="raffles">
          <li :for={raffle <- result}>
            <.link navigate={~p"/raffles/#{raffle}"}>
              <img src={raffle.image_path} /> {raffle.prize}
            </.link>
          </li>
        </ul>
      </.async_result>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :ticket, Ticket, required: true

  def ticket(assigns) do
    ~H"""
    <div class="ticket" id={@id}>
      <span class="timeline"></span>
      <section>
        <div class="price-paid">
          ${@ticket.price}
        </div>
        <div>
          <span class="username">
            {@ticket.user.username}
          </span>
          bought a ticket
          <blockquote>
            {@ticket.comment}
          </blockquote>
        </div>
      </section>
    </div>
    """
  end

  def handle_event("validate", %{"ticket" => ticket_params}, socket) do
    scope = socket.assigns.current_scope

    changeset =
      Tickets.change_ticket(
        scope,
        %Ticket{user_id: scope.user.id, price: socket.assigns.raffle.ticket_price},
        ticket_params
      )

    socket = assign(socket, :form, to_form(changeset, action: :validate))

    {:noreply, socket}
  end

  def handle_event("save", %{"ticket" => ticket_params}, socket) do
    %{raffle: raffle, current_scope: scope} = socket.assigns

    case Tickets.create_ticket(scope, raffle, ticket_params) do
      {:ok, _ticket} ->
        changeset = Ecto.Changeset.change(%Ticket{})

        # IO.inspect(socket.assigns.streams.tickets)

        socket =
          socket
          |> assign(:form, to_form(changeset))

        # IO.inspect(socket.assigns.streams.tickets)

        {:noreply, socket}

      {:error, changeset} ->
        socket = assign(socket, :form, to_form(changeset))

        {:noreply, socket}
    end
  end

  def handle_info({:ticket_created, ticket}, socket) do
    socket =
      socket
      |> stream_insert(:tickets, ticket, at: 0)
      |> update(:ticket_count, &(&1 + 1))
      |> update(:ticket_sum, &(&1 + ticket.price))

    {:noreply, socket}
  end

  def handle_info({:raffle_updated, raffle}, socket) do
    {:noreply, assign(socket, :raffle, raffle)}
  end

  def handle_info({:user_joined, presence}, socket) do
    {:noreply, stream_insert(socket, :presences, presence)}
  end

  def handle_info({:user_left, presence}, socket) do
    if presence.metas == [] do
      {:noreply, stream_delete(socket, :presences, presence)}
    else
      {:noreply, stream_insert(socket, :presences, presence)}
    end
  end
end
